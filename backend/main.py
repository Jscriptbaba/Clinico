"""
Clinico Backend - FastAPI Server
Handles all AI processing, agent orchestration, and data management.
"""
import os
from fastapi import FastAPI, UploadFile, File, HTTPException, Form, WebSocket, WebSocketDisconnect
from fastapi.responses import HTMLResponse, StreamingResponse
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
from typing import Optional, List
from datetime import datetime
import uvicorn
import numpy as np
from uuid import uuid4
import json

from models.model_manager import model_manager
from database.db_manager import db_manager
from agent.diagnostic_agent import diagnostic_agent

# Initialize FastAPI app
app = FastAPI(
    title="Clinico Backend",
    description="Privacy-first medical AI backend using HAI-DEF models",
    version="1.0.0"
)

# In-memory store for background analysis jobs {request_id -> status dict}
_analysis_store: dict = {}

# CORS middleware for Flutter apps
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # In production, specify exact origins
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Mount static files
app.mount("/data", StaticFiles(directory="data"), name="data")

# --- WebSocket Connection Manager ---
class ConnectionManager:
    def __init__(self):
        # Maps session_id -> {"doctor": WebSocket, "patient": WebSocket}
        self.active_connections: dict[str, dict[str, WebSocket]] = {}

    async def connect(self, websocket: WebSocket, session_id: str, client_type: str):
        await websocket.accept()
        if session_id not in self.active_connections:
            self.active_connections[session_id] = {}
        self.active_connections[session_id][client_type] = websocket
        print(f"[{client_type.upper()}] Connected to session {session_id}")

    def disconnect(self, session_id: str, client_type: str):
        if session_id in self.active_connections:
            if client_type in self.active_connections[session_id]:
                del self.active_connections[session_id][client_type]
            if not self.active_connections[session_id]:
                del self.active_connections[session_id]
        print(f"[{client_type.upper()}] Disconnected from session {session_id}")

    async def broadcast_to(self, session_id: str, target_client: str, message: dict):
        if session_id in self.active_connections and target_client in self.active_connections[session_id]:
            try:
                await self.active_connections[session_id][target_client].send_json(message)
            except Exception as e:
                print(f"Error sending to {target_client}: {e}")

manager = ConnectionManager()
# ------------------------------------

# Request/Response models
class PatientCreate(BaseModel):
    date_of_birth: str
    blood_type: Optional[str] = None
    allergies: Optional[list] = []
    status: Optional[str] = "Stable"


class ConsultationCreate(BaseModel):
    patient_id: str


class DiagnosticResponse(BaseModel):
    status: str
    diagnostic_report: Optional[dict] = None
    missing_data: Optional[list] = None
    family_history: Optional[dict] = None
    genogram_svg: Optional[str] = None


# Startup event
@app.on_event("startup")
async def startup_event():
    """Initialize database and verify models on startup."""
    print("🚀 Starting Clinico Backend...")
    
    try:
        # Initialize database schema
        await db_manager.initialize_schema()
        print("✓ Database initialized")
        
        # Warm up models (optional - can be lazy loaded)
        # await model_manager.transcribe_audio("test.wav")  # This will fail but load the model
        
        print("✓ Backend ready!")
        
    except Exception as e:
        print(f"✗ Startup failed: {str(e)}")


# Health check
@app.get("/health")
async def health_check():
    """Health check endpoint."""
    import torch
    return {
        "status": "healthy",
        "mps_available": torch.backends.mps.is_available(),
        "database": "connected"
    }


# Patient endpoints
@app.post("/patients")
async def create_patient(patient: PatientCreate):
    """Create a new patient."""
    try:
        patient_id = await db_manager.create_patient({
            'date_of_birth': patient.date_of_birth,
            'blood_type': patient.blood_type,
            'allergies': patient.allergies,
            'status': patient.status
        })
        return {"patient_id": str(patient_id)}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/patients/{patient_id}")
async def get_patient(patient_id: str):
    """Get patient details."""
    patient = await db_manager.get_patient(patient_id)
    if not patient:
        raise HTTPException(status_code=404, detail="Patient not found")
    return patient


# --- Accessible Live Consultation Endpoints ---

@app.get("/patient-chat/{session_id}", response_class=HTMLResponse)
async def get_patient_chat(session_id: str):
    """Serve the HTML chat interface for the patient's phone."""
    try:
        with open("data/patient_chat.html", "r") as f:
            html_content = f.read()
            # Inject the session ID into the HTML
            html_content = html_content.replace("{{SESSION_ID}}", session_id)
            return HTMLResponse(content=html_content)
    except FileNotFoundError:
        raise HTTPException(status_code=404, detail="Chat interface not found")


@app.websocket("/ws/consultation/{session_id}/{client_type}")
async def websocket_endpoint(websocket: WebSocket, session_id: str, client_type: str):
    """
    WebSocket endpoint for real-time Accessible consultation chat.
    client_type must be either 'doctor' or 'patient'.
    This endpoint ONLY relays text messages between the two clients.
    Audio processing is handled entirely by the POST endpoints.
    """
    if client_type not in ["doctor", "patient"]:
        await websocket.close(code=1008)
        return

    await manager.connect(websocket, session_id, client_type)
    target_client = "patient" if client_type == "doctor" else "doctor"
    print(f"[WS DEBUG] {client_type} connected to session {session_id}")
    
    try:
        while True:
            # We expect only text data now
            data = await websocket.receive_text()
            
            try:
                message = json.loads(data)
                
                # If doctor sends an approved transcript segment, forward to patient
                if client_type == "doctor" and message.get("type") == "transcript":
                    await manager.broadcast_to(session_id, "patient", {
                        "sender": "doctor",
                        "text": message.get("text", "")
                    })
                
                # If patient types a response, forward to doctor
                elif client_type == "patient" and message.get("type") == "chat":
                    await manager.broadcast_to(session_id, "doctor", {
                        "sender": "patient",
                        "text": message.get("text", "")
                    })

            except json.JSONDecodeError:
                print(f"Invalid JSON received from {client_type}")

    except WebSocketDisconnect:
        manager.disconnect(session_id, client_type)
        await manager.broadcast_to(session_id, target_client, {
            "type": "system",
            "text": f"{client_type.capitalize()} disconnected."
        })
    except Exception as e:
        print(f"WebSocket Error: {e}")
        manager.disconnect(session_id, client_type)

# ----------------------------------------------


class StatusUpdate(BaseModel):
    status: str

@app.patch("/patients/{patient_id}/status")
async def update_patient_status(patient_id: str, status_update: StatusUpdate):
    """Manually update patient status (Doctor Override)."""
    try:
        await db_manager.update_patient_status(patient_id, status_update.status)
        return {"status": "success", "new_status": status_update.status}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/patients")
async def get_all_patients():
    """Get all patients for Doctor Portal."""
    try:
        patients = await db_manager.get_all_patients()
        return patients
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/dashboard/stats")
async def get_dashboard_stats():
    """Get aggregated dashboard statistics."""
    try:
        patients = await db_manager.get_all_patients()
        total = len(patients)
        severe = len([p for p in patients if p['status'] == 'Critical'])
        moderate = len([p for p in patients if p['status'] == 'Moderate'])
        mild = len([p for p in patients if p['status'] == 'Stable' or p['status'] == 'Mild'])
        
        return {
            "total_patients": total,
            "severe": severe,
            "moderate": moderate,
            "mild": mild
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/patients/{patient_id}/genogram/extract")
async def extract_genogram(patient_id: str, transcript: Optional[str] = Form(None)):
    """
    Extract family history from transcript (Live or Consolidated).
    """
    try:
        input_text = ""
        
        # If transcript provided (Live typing), use it
        if transcript:
            input_text = transcript
        else:
            # Otherwise fetch historical (Consolidated)
            consultations = await db_manager.get_all_consultations(patient_id, include_transcript=True)
            input_text = "\n\n".join([
                f"Consultation {c['created_at']}:\n{c.get('transcript', '')}" 
                for c in consultations 
                if c.get('transcript')
            ])
        
        if not input_text.strip():
            return {"nodes": [], "edges": []}

        # 2. Extract using Agent Tool
        from agent.tools.genogram_tool import extract_genogram_data
        
        state = {'transcript': input_text}
        result_state = await extract_genogram_data(state)
        
        genogram_data = result_state.get('genogram_data', {'nodes': [], 'edges': []})
        
        # 3. Save to DB (only if comprehensive/historical, maybe skip for live streaming to avoid spamming DB?)
        # For this "Live" feature, we might just want to return it to UI for ephemeral visualization 
        # unless it's a "Finalize" action. 
        # Let's save it to 'family_history' table anyway as "latest draft".
        if genogram_data.get('nodes'):
             await db_manager.save_family_history(patient_id, genogram_data)
        
        return genogram_data

    except Exception as e:
        print(f"Genogram Extraction Error: {e}")
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/patients/{patient_id}/genogram")
async def get_genogram(patient_id: str):
    """Get stored family history for Genogram."""
    try:
        history = await db_manager.get_family_history(patient_id)
        return history
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


# Triage endpoints
@app.post("/triage")
async def triage_patient(
    patient_id: Optional[str] = Form(None), 
    text: Optional[str] = Form(None),
    audio: Optional[UploadFile] = File(None)
):
    """
    Phase A: Symptom Intake.
    Accepts Text OR Audio -> Generates Triage Protocol JSON.
    """
    try:
        symptom_text = ""
        
        # 1. Process Input (Audio -> Text if needed)
        if audio:
            # Save temporary audio file
            audio_path = f"data/temp_triage_{audio.filename}"
            os.makedirs(os.path.dirname(audio_path), exist_ok=True)
            
            with open(audio_path, "wb") as f:
                content = await audio.read()
                f.write(content)
            
            # Transcribe
            symptom_text = await model_manager.transcribe_audio(audio_path)
            
            # Cleanup
            os.remove(audio_path)
            
        elif text:
            symptom_text = text
        else:
            raise HTTPException(status_code=400, detail="Must provide either text or audio")

        if not symptom_text.strip():
             raise HTTPException(status_code=400, detail="Could not detect any symptoms from input")

        # 2. Generate Protocol (Brain: MedGemma)
        print(f"Generating Triage Protocol for: {symptom_text}")
        protocol = await model_manager.generate_triage_protocol(symptom_text)

        # 3. Update Patient Status from Protocol
        if patient_id and protocol.get("priority_status"):
             await db_manager.update_patient_status(patient_id, protocol["priority_status"])
        
        return protocol

    except Exception as e:
        print(f"Triage Error: {e}")
        raise HTTPException(status_code=500, detail=str(e))





# Rare Case RAG Endpoints
@app.post("/cases/search")
async def search_similar_cases(image: UploadFile = File(...)):
    """Find similar cases from the hospital repository using MedSigLIP embeddings."""
    try:
        # 1. Save query image
        query_path = f"data/queries/{uuid4()}_{image.filename}"
        os.makedirs(os.path.dirname(query_path), exist_ok=True)
        
        with open(query_path, "wb") as f:
            content = await image.read()
            f.write(content)
            
        # 2. Validate and Classify Modality to strictly filter RAG
        validation = await model_manager.classify_and_validate_image(query_path)
        query_modality = validation.get("modality", "unknown")
        
        # 3. Encode query image
        query_embedding = await model_manager.encode_image(query_path)
        
        # 4. Fetch all hospital case embeddings
        all_cases = await db_manager.get_all_hospital_cases_with_embeddings()
        
        if not all_cases:
            return []
            
        # 5. Strictly filter by modality to avoid mathematical cross-contamination
        filtered_cases = [c for c in all_cases if c.get('modality') == query_modality]
        
        if not filtered_cases:
            return []
            
        # Convert bytes to numpy
        case_embeddings = [np.frombuffer(c['embedding'], dtype=np.float32) for c in filtered_cases]
        
        # 6. Find similar
        top_indices = await model_manager.find_similar_images(
            query_embedding, 
            case_embeddings, 
            top_k=3
        )
        
        # 7. Fetch details
        results = []
        for idx in top_indices:
            case_data = filtered_cases[idx]
            full_case = await db_manager.get_hospital_case_by_id(case_data['case_id'])
            if full_case:
                results.append(full_case)
                
        return results
        
    except Exception as e:
        print(f"RAG Search Error: {e}")
        raise HTTPException(status_code=500, detail=str(e))


@app.post("/scan/detect")
async def detect_findings(image: UploadFile = File(...)):
    """Upload scan, start analysis in background, return request_id for polling."""
    import asyncio

    request_id = str(uuid4())
    _analysis_store[request_id] = {"status": "running", "stage": "Saving image", "detail": "Writing uploaded file to disk"}

    # Read the file immediately while the UploadFile object is still valid
    file_bytes = await image.read()
    filename = image.filename

    async def run_analysis():
        try:
            scan_path = f"data/scans/{request_id}_{filename}"
            os.makedirs(os.path.dirname(scan_path), exist_ok=True)
            with open(scan_path, "wb") as f:
                f.write(file_bytes)

            def _update(stage, detail=""):
                _analysis_store[request_id].update({"stage": stage, "detail": detail})

            _update("Classifying modality", "Identifying scan type and checking image quality")
            validation = await model_manager.classify_and_validate_image(scan_path)

            if not validation["is_valid"]:
                if os.path.exists(scan_path):
                    os.remove(scan_path)
                _analysis_store[request_id] = {"status": "error", "message": f"Image rejected: {validation['reason']}"}
                return

            modality = validation.get("modality", "unknown")
            _update(f"Modality identified: {modality.upper()}", "Selecting specialised clinical analysis prompt")

            async def progress_callback(stage: str, detail: str):
                _update(stage, detail)

            result = await model_manager.detect_findings(scan_path, modality=modality, progress_callback=progress_callback)
            result["modality"] = modality
            result["image_path"] = scan_path

            _analysis_store[request_id] = {"status": "done", "result": result}
        except Exception as e:
            _analysis_store[request_id] = {"status": "error", "message": str(e)}

    asyncio.create_task(run_analysis())
    return {"request_id": request_id}


@app.get("/scan/progress/{request_id}")
async def get_analysis_progress(request_id: str):
    """Poll for current analysis progress stage."""
    entry = _analysis_store.get(request_id)
    if not entry:
        raise HTTPException(status_code=404, detail="Unknown request_id")
    return entry



class ChatRequest(BaseModel):
    image_path: str
    message: str
    region: Optional[dict] = None

@app.post("/scan/chat")
async def chat_scan(request: ChatRequest):
    """Chat with VLM about a scan or specific region."""
    try:
        response_text = await model_manager.chat_about_scan(
            image_path=request.image_path,
            message=request.message,
            region=request.region
        )
        return {"response": response_text}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


class ClinicalReportRequest(BaseModel):
    image_path: str
    modality: str = "Unknown"
    findings: List[dict] = []
    assessment: str = ""
    recommendation: str = ""
    doctor_annotations: List[dict] = []
    doctor_diagnosis: str = ""
    # Patient demographics (optional — demo defaults used if not provided)
    patient_name: str = "John Doe"
    patient_dob: str = "05/12/1978"
    referring_physician: str = "Dr. Jane Smith"

@app.post("/scan/generate-report")
async def generate_clinical_report(request: ClinicalReportRequest):
    """
    Generate a formal radiology-style clinical report using MedGemma VLM.
    Synthesises AI findings, AI assessment/recommendation, doctor annotations,
    and doctor's confirmed diagnosis into a professionally formatted plain-text report.
    """
    try:
        # ── Build a rich context string ────────────────────────────────────────
        findings_text = "\n".join(
            f"  - {f.get('label', 'Finding')}: {f.get('description', '')}"
            for f in request.findings
        ) or "  No specific findings documented."

        annotations_text = ""
        if request.doctor_annotations:
            parts = []
            for i, ann in enumerate(request.doctor_annotations):
                note = ann.get('note', '').strip()
                if note:
                    region_label = chr(65 + i)  # A, B, C …
                    parts.append(f"  Region {region_label}: {note}")
            if parts:
                annotations_text = "\n".join(parts)

        diagnosis_line = (
            request.doctor_diagnosis.strip()
            if request.doctor_diagnosis.strip() and request.doctor_diagnosis.strip() != "Pending Review"
            else "(Pending specialist confirmation)"
        )

        today = datetime.now().strftime("%B %d, %Y")
        exam_label = request.modality.upper()

        prompt = f"""You are a senior radiologist writing a formal clinical imaging report.
Below is the raw data from an AI-assisted image analysis session, including patient demographics, AI model findings, and the attending doctor's input.

Synthesise ALL of this information into a single, professional, properly formatted radiology report. The doctor's input takes precedence over AI findings where there is any conflict.

=== RAW DATA ===
PATIENT: {request.patient_name}
DOB: {request.patient_dob}
DATE OF EXAM: {today}
EXAM: {exam_label}
REFERRING PHYSICIAN: {request.referring_physician}

AI FINDINGS:
{findings_text}

AI ASSESSMENT:
{request.assessment or "Not provided."}

AI RECOMMENDATION:
{request.recommendation or "Not provided."}

DOCTOR'S ANNOTATED OBSERVATIONS:
{annotations_text if annotations_text else "None."}

DOCTOR'S CONFIRMED DIAGNOSIS:
{diagnosis_line}
=== END RAW DATA ===

Write the report using EXACTLY this template structure (keep all section headers in uppercase):

FINDINGS:
- [First discrete clinical observation as a standalone bullet. Do NOT start with a sentence describing the patient or the exam type — go straight into findings.]
- [Second finding, if present]
- [Each finding and each doctor annotation on its own separate bullet line. Do not combine them into a paragraph.]

CLINICAL INDICATION:
[Write 1-2 sentences about the REASON the imaging was requested. Focus on referring symptoms or clinical concern that prompted the study — do NOT restate the diagnosis or repeat findings here. Example style: "48-year-old male with chronic shortness of breath and haemoptysis. Referred to evaluate for pulmonary malignancy."]

IMPRESSION (ASSESSMENT):
[Concise clinical impression. State the doctor's confirmed diagnosis clearly as the primary impression.]

RECOMMENDATION:
[Clinical next steps, follow-up imaging, or referrals.]

IMPORTANT: Return ONLY the formatted report text. No extra commentary, no JSON, no markdown code blocks. Plain text only."""

        report_text = await model_manager.generate_text(prompt, max_tokens=1024)

        # Strip any accidental markdown fences
        import re
        report_text = re.sub(r'```[a-z]*\n?', '', report_text).strip()

        return {
            "report": report_text,
            "generated_at": today,
            "patient_name": request.patient_name,
            "patient_dob": request.patient_dob,
            "referring_physician": request.referring_physician,
            "exam_label": exam_label,
        }

    except Exception as e:
        import traceback
        traceback.print_exc()
        raise HTTPException(status_code=500, detail=str(e))


@app.post("/cases/seed")
async def seed_rare_cases():
    """Seed database with dummy rare cases for demo."""
    try:
        # Create dummy embeddings
        # We need actual files for encode_image? 
        # No, we can just insert random embeddings directly for seed
        
        cases = [
            {
                "title": "Dermatofibrosarcoma Protuberans", 
                "description": "A rare soft tissue sarcoma of the skin. Often initially mistaken for a scar or cyst.",
                "diagnosis": "Sarcoma",
                "image_path": "assets/cases/case1.jpg",
                "citations": [
                    {"source": "NORD (National Organization for Rare Disorders)", "snippet": "DFSP is a rare soft tissue sarcoma...", "url": "https://rarediseases.org"},
                    {"source": "Mayo Clinic", "snippet": "Treatment usually involves surgery to remove the cancer...", "url": "https://www.mayoclinic.org"}
                ]
            },
            {
                "title": "Stevens-Johnson Syndrome", 
                "description": "A rare, serious disorder of the skin and mucous membranes. Usually a reaction to medication.",
                "diagnosis": "Dermatological Emergency",
                "image_path": "assets/cases/case2.jpg",
                "citations": [
                    {"source": "FDA Safety Alerts", "snippet": "SJS is a known risk for certain anticonvulsants...", "url": "https://www.fda.gov"}
                ]
            },
            {
                "title": "Kawasaki Disease", 
                "description": "Condition that causes inflammation in the walls of some blood vessels in the body.",
                "diagnosis": "Vasculitis",
                "image_path": "assets/cases/case3.jpg",
                "citations": [
                    {"source": "American Heart Association", "snippet": "Early treatment with IVIG is critical...", "url": "https://www.heart.org"}
                ]
            }
        ]
        
        for c in cases:
            # Generate random embedding
            emb = np.random.rand(512).astype(np.float32).tobytes()
            await db_manager.add_rare_case(
                c['title'], 
                c['description'], 
                c['image_path'], 
                emb, 
                c['diagnosis']
            )
            
        return {"status": "seeded", "count": len(cases)}
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.post("/patients/seed")
async def seed_patients():
    """Seed database with dummy patients and consultations."""
    try:
        # 1. Create Patients
        patients = [
            {"date_of_birth": "1980-05-15", "blood_type": "A+", "allergies": ["Penicillin"], "status": "Critical"},
            {"date_of_birth": "1992-11-20", "blood_type": "O-", "allergies": [], "status": "Moderate"},
            {"date_of_birth": "1975-03-10", "blood_type": "B+", "allergies": ["Peanuts"], "status": "Stable"},
            {"date_of_birth": "1988-07-08", "blood_type": "AB+", "allergies": [], "status": "Stable"},
            {"date_of_birth": "1995-01-30", "blood_type": "O+", "allergies": ["Latex"], "status": "Stable"},
        ]
        
        created_patient_ids = []
        for p in patients:
            pid = await db_manager.create_patient(p)
            created_patient_ids.append(pid)
            
        # 2. Create Consultations for the first patient (Critical)
        if created_patient_ids:
            p1_id = created_patient_ids[0]
            
            # Consult 1: Recent, Critical
            c1_id = await db_manager.create_consultation(p1_id, "data/dummy_audio_1.wav")
            await db_manager.update_consultation(c1_id, {
                "transcript": "Patient complains of severe chest pain radiating to the left arm. Shortness of breath noted. History of hypertension.",
                "soap_notes": {
                    "subjective": "Severe chest pain, radiating to left arm. SOB.",
                    "objective": "BP 160/100, HR 110. Diaphoretic.",
                    "assessment": "Possible Acute Myocardial Infarction.",
                    "plan": "Immediate ECG, Troponin I/T levels. Administer Aspirin and Nitroglycerin."
                },
                "doctor_notes": "Urgent cardio consult requested."
            })
            
            # Consult 2: Older, Follow-up
            c2_id = await db_manager.create_consultation(p1_id, "data/dummy_audio_2.wav")
            await db_manager.update_consultation(c2_id, {
                "transcript": "Follow up for hypertension. Patient reports taking medication regularly. BP is slightly elevated today.",
                "soap_notes": {
                    "subjective": "Medication compliance good. No new complaints.",
                    "objective": "BP 145/90. HR 78.",
                    "assessment": "Hypertension, poorly controlled.",
                    "plan": "Increase lisinopril dosage. Monitor BP daily."
                }
            })

            # Create Consultations for the second patient (Moderate)
            p2_id = created_patient_ids[1]
            c3_id = await db_manager.create_consultation(p2_id, "data/dummy_audio_3.wav")
            await db_manager.update_consultation(c3_id, {
                "transcript": "Patient presents with persistent cough and low-grade fever for 3 days. Negative COVID test.",
                "soap_notes": {
                    "subjective": "Cough x3 days, mild fever.",
                    "objective": "Temp 38.1C, Lungs clear on auscultation.",
                    "assessment": "Viral URI.",
                    "plan": "Supportive care, hydration. Return if worsening."
                }
            })

        return {"status": "seeded", "patients": len(created_patient_ids), "consultations": 3}

    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))



# Report generation endpoints
class ReportRequest(BaseModel):
    transcript: str

@app.post("/report")
async def generate_report(request: ReportRequest):
    """
    Phase C: Synthesis.
    Accepts Transcript -> Generates SOAP Note JSON.
    """
    try:
        print(f"Generating SOAP Note for transcript length: {len(request.transcript)}")
        if not request.transcript.strip():
             raise HTTPException(status_code=400, detail="Transcript cannot be empty")

        soap_note = await model_manager.generate_soap_note(request.transcript)
        return soap_note

    except Exception as e:
        print(f"Report Generation Error: {e}")
        raise HTTPException(status_code=500, detail=str(e))


from fastapi import BackgroundTasks

async def run_agent_background(patient_id: str, consultation_id: str, audio_path: str, transcript: str):
    """
    Background task to run the heavy diagnostic agent.
    """
    try:
        print(f"Running background agent for {consultation_id}...")
        result = await diagnostic_agent.process_consultation(
            patient_id=patient_id,
            consultation_id=str(consultation_id),
            audio_path=audio_path if audio_path else "",
            transcript=transcript
        )
        
        with open("logs/debug_consultation.log", "a") as log_file:
             log_file.write(f"\n--- Consultation {consultation_id} Result ---\n")
             log_file.write(str(result))
             log_file.write("\n------------------------------------------\n")

        # Update consultation with results
        if result['status'] == 'complete' or result.get('diagnostic_report'):
             # Ensure we save the report even if "incomplete" but forced
            await db_manager.update_consultation(
                consultation_id=consultation_id,
                data={
                    'transcript': result.get('partial_results', {}).get('transcript', transcript),
                    'soap_notes': result.get('diagnostic_report', {})
                }
            )
            
            # Update Patient Status if available in SOAP notes
            if result.get('diagnostic_report') and result['diagnostic_report'].get('patient_status'):
                 await db_manager.update_patient_status(patient_id, result['diagnostic_report']['patient_status'])

        print(f"Background agent finished for {consultation_id}")
    except Exception as e:
        print(f"Background agent failed: {e}")

# Consultation endpoints
@app.post("/consultations")
async def create_consultation(
    background_tasks: BackgroundTasks,
    patient_id: str = Form(...), 
    audio: Optional[UploadFile] = File(None),
    transcript: Optional[str] = Form(None),
    consultation_type: str = Form('consultation')  # 'pre_consultation' or 'consultation'
):
    """
    Create a new consultation and start agent processing in BACKGROUND.
    Returns immediately after initial transcription or setup.
    """
    try:
        audio_path = None
        current_transcript = transcript
        
        # 1. Handle Audio (Standard Mode)
        if audio:
            audio_path = f"data/consultations/{patient_id}_{audio.filename}"
            os.makedirs(os.path.dirname(audio_path), exist_ok=True)
            
            with open(audio_path, "wb") as f:
                content = await audio.read()
                f.write(content)
                
            # If no transcript was provided from Accessible Mode chat, transcribe the full file now
            if not current_transcript:
                print(f"Transcribing full audio file for consultation...")
                current_transcript = await model_manager.transcribe_audio(audio_path)
                print(f"Full transcript generated: {len(current_transcript)} chars")
        
        # 2. Create consultation record
        consultation_id = await db_manager.create_consultation(
            patient_id=patient_id,
            audio_path=audio_path,  # Can be None now
            consultation_type=consultation_type
        )
        
        # 3. Trigger diagnostic agent (BACKGROUND)
        if current_transcript:
            # Manually update transcript in DB first (so it's there immediately)
            await db_manager.update_consultation(
                consultation_id, 
                {'transcript': current_transcript}
            )
        
        # Schedule the heavy lifting
        background_tasks.add_task(
            run_agent_background, 
            patient_id, 
            consultation_id, 
            audio_path, 
            current_transcript or ""
        )
        
        # Return immediately
        return {
            "consultation_id": str(consultation_id),
            "status": "processing",
            "message": "Consultation started in background",
            "transcript": current_transcript or ""
        }
        
    except Exception as e:
        print(f"Error creating consultation: {e}")
        raise HTTPException(status_code=500, detail=str(e))


@app.post("/consultations/transcribe_segment")
async def transcribe_segment(audio: UploadFile = File(...)):
    """
    Accessible Mode: Transcribe a discrete segment of audio synchronously.
    """
    try:
        # Save temporary segment
        segment_path = f"data/temp_segment_{uuid4()}_{audio.filename}"
        os.makedirs(os.path.dirname(segment_path), exist_ok=True)
        
        with open(segment_path, "wb") as f:
            content = await audio.read()
            f.write(content)
            
        print(f"Transcribing segment: {segment_path}")
        transcript = await model_manager.transcribe_audio(segment_path)
        
        # Cleanup temp file
        os.remove(segment_path)
        
        return {"transcript": transcript}
        
    except Exception as e:
        print(f"Error transcribing segment: {e}")
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/consultations")
async def get_consultations(patient_id: Optional[str] = None, consultation_type: Optional[str] = None):
    """Get all consultations, optionally filtered by patient and/or consultation type."""
    try:
        # In a real app, you might want pagination here
        consultations = await db_manager.get_all_consultations(patient_id=patient_id, consultation_type=consultation_type)
        return consultations
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


# Lab results endpoints
@app.post("/lab-results/{patient_id}")
async def upload_lab_result(patient_id: str, lab_image: UploadFile = File(...)):
    """Upload and parse a lab result image."""
    try:
        # Save image
        image_path = f"data/labs/{patient_id}_{lab_image.filename}"
        os.makedirs(os.path.dirname(image_path), exist_ok=True)
        
        with open(image_path, "wb") as f:
            content = await lab_image.read()
            f.write(content)
        
        # Use Agent Tool for OCR + Parsing
        from agent.tools.lab_parser_tool import parse_lab_report
        
        # Create mock state for tool
        state = {'lab_image_path': image_path}
        result_state = await parse_lab_report(state)
        
        if result_state.get('error'):
             raise Exception(result_state['error'])
             
        # Extract results
        lab_results_list = result_state.get('lab_results', [])
        if lab_results_list:
            lab_data = lab_results_list[0] # Get the first result
            # Enrich with metadata
            lab_data['image_path'] = image_path
            # Default date if not parsed
            if 'test_date' not in lab_data:
                 lab_data['test_date'] = datetime.now().date().isoformat()
        else:
            # Fallback if parsing returned nothing but no error
            lab_data = {
                'test_type': 'Unknown (Parse Failed)',
                'image_path': image_path,
                'structured_data': {'results': []},
                'test_date': datetime.now().date().isoformat()
            }
        
        lab_id = await db_manager.add_lab_result(patient_id, lab_data)
        
        return {"lab_id": str(lab_id), "status": "uploaded", "parsed_data": lab_data}
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/patients/{patient_id}/records")
async def get_patient_records(patient_id: str):
    """
    Get aggregated medical records (Lab, Audio, Scans) for timelines.
    """
    try:
        # 1. Lab Results
        labs = await db_manager.get_patient_lab_results(patient_id)
        
        # 2. Respiratory Analysis (Disabled)
        respiratory = []
        
        # 3. Scans
        scans = await db_manager.get_patient_scans(patient_id)

        # 4. Consultations (already exists)
        consultations = await db_manager.get_all_consultations(patient_id)
        
        # 5. Extract Vitals for Trends
        vitals_history = []
        for c in consultations:
            try:
                # Mock parsing logic: look for "BP X/Y" and "HR Z" in objective
                soap = c.get('soap_notes', {})
                if isinstance(soap, str):
                    import json
                    try:
                        soap = json.loads(soap)
                    except:
                        soap = {}
                
                objective = soap.get('objective', '') if isinstance(soap, dict) else ''
                
                import re
                bp_match = re.search(r'BP\s*(\d+)/(\d+)', objective)
                hr_match = re.search(r'HR\s*(\d+)', objective)
                
                if bp_match or hr_match:
                    entry = {'date': c['created_at']}
                    if bp_match:
                        entry['systolic'] = int(bp_match.group(1))
                        entry['diastolic'] = int(bp_match.group(2))
                    if hr_match:
                        entry['hr'] = int(hr_match.group(1))
                    vitals_history.append(entry)
            except Exception as e:
                print(f"Error parsing vitals: {e}")
                pass
        
        # Sort by date
        vitals_history.sort(key=lambda x: x['date'])
        
        # 6. Aggregate Lab Trends (New Phase 3 Feature)
        lab_trends = {}
        for lab in labs:
            test_date = lab.get('test_date', '')
            data = lab.get('data', {})
            results = data.get('results', [])
            
            if isinstance(results, list):
                for item in results:
                    try:
                        name = item.get('test_name', 'Unknown')
                        val_raw = item.get('value')
                        unit = item.get('unit', '')
                        
                        # Normalize name (simple strip/case)
                        name = name.strip()
                        
                        # Extract numeric value
                        val = 0.0
                        if isinstance(val_raw, (int, float)):
                            val = float(val_raw)
                        elif isinstance(val_raw, str):
                            # Regex to find first float number
                            import re
                            match = re.search(r"(\d+(\.\d+)?)", val_raw)
                            if match:
                                val = float(match.group(1))
                            else:
                                continue # Skip if no number found
                        else:
                            continue

                        if name not in lab_trends:
                            lab_trends[name] = []
                        
                        lab_trends[name].append({
                            "date": test_date,
                            "value": val,
                            "unit": unit,
                            "original_report_id": lab['id']
                        })
                    except Exception as e:
                        print(f"Error extracting lab trend item: {e}")
                        continue
        
        # Sort trends by date
        for name in lab_trends:
            lab_trends[name].sort(key=lambda x: x['date'])
        
        return {
            "labs": labs,
            "respiratory": respiratory,
            "scans": scans,
            "consultations": consultations,
            "vitals_history": vitals_history,
            "lab_trends": lab_trends
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

from pydantic import BaseModel

class FinalizeScanRequest(BaseModel):
    patient_id: str
    image_path: str
    analysis: dict
    title: str = "Analysis"
    description: str = ""
    diagnosis: str = ""
    modality: str = "Unknown"
    contributing_doctor: str = "Dr. Sam Hellena"

@app.post("/scans/finalize")
async def finalize_scan(request: FinalizeScanRequest):
    """Saves to personal history AND the anonymized hospital repository."""
    try:
        # Enrich the analysis blob with the diagnosis and any top-level fields so
        # the personal scan history (scans table) has everything it needs.
        enriched_analysis = dict(request.analysis or {})
        enriched_analysis['diagnosis'] = request.diagnosis
        # Also carry over assessment and recommendation if present in analysis
        # (they are already in enriched_analysis from request.analysis)

        # 1. Save to doctor's personal history
        scan_id = await db_manager.add_scan(
            patient_id=request.patient_id, 
            image_path=request.image_path, 
            analysis=enriched_analysis
        )
        
        # 2. Compute embedding for the image
        embedding = await model_manager.encode_image(request.image_path)
        embedding_bytes = embedding.astype(np.float32).tobytes()
        
        # 3. Save anonymized case to hospital repository
        findings_list = request.analysis.get("findings", []) if request.analysis else []
        doctor_annotations_list = request.analysis.get("doctor_annotations", []) if request.analysis else []
        assessment_text = enriched_analysis.get("assessment")
        recommendation_text = enriched_analysis.get("recommendation")
        case_id = await db_manager.add_hospital_case(
            title=request.title,
            description=request.description,
            image_path=request.image_path,
            embedding=embedding_bytes,
            diagnosis=request.diagnosis,
            modality=request.modality,
            contributing_doctor=request.contributing_doctor,
            findings=findings_list,
            doctor_annotations=doctor_annotations_list,
            assessment=assessment_text,
            recommendation=recommendation_text,
        )
        
        return {"status": "success", "scan_id": scan_id, "hospital_case_id": case_id}
    except Exception as e:
        print(f"Finalize Scan Error: {e}")
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/scans/{patient_id}")
async def upload_scan(patient_id: str, image: UploadFile = File(...)):
    """Upload a new scan."""
    try:
        image_path = f"data/scans/{patient_id}_{image.filename}"
        os.makedirs(os.path.dirname(image_path), exist_ok=True)
        
        with open(image_path, "wb") as f:
            content = await image.read()
            f.write(content)
            
        scan_id = await db_manager.add_scan(patient_id, image_path)
        return {"scan_id": scan_id, "status": "uploaded"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/scans/{scan_id}/analyze")
async def analyze_scan(scan_id: str):
    """Run AI analysis on an existing scan."""
    try:
        # 1. Get scan record
        scan = await db_manager.get_scan(scan_id)
        if not scan:
             raise HTTPException(status_code=404, detail="Scan not found")
             
        image_path = scan['image_path']
        
        # 2. Run Analysis
        # Ensure model dependencies are loaded (this happens inside model_manager methods)
        findings = await diagnostic_agent.model_manager.detect_findings(image_path)
        
        # 3. Update DB
        analysis_result = {
            "findings": findings,
            "analyzed_at": datetime.now().isoformat()
        }
        await db_manager.update_scan_analysis(scan_id, analysis_result)
        
        return analysis_result
        
    except Exception as e:
        print(f"Analysis error: {e}")
        raise HTTPException(status_code=500, detail=str(e))

# ==========================================
# ADMIN & DATA ENGINE ENDPOINTS
# ==========================================

@app.get("/admin/stats")
async def get_admin_stats():
    """Get metadata about the anonymized dataset and the full list of selectable cases."""
    try:
        cases_list = await db_manager.get_all_hospital_cases_with_embeddings()
        
        total_analyses = 0
        reviewed_analyses = 0
        pending_reviews = 0
        modality_set = set()
        selectable_cases = []
        
        for case in cases_list:
            full_case = await db_manager.get_hospital_case_by_id(case['case_id'])
            if not full_case:
                continue

            total_analyses += 1
            diagnosis = full_case.get('diagnosis', 'Pending Review')
            mod_str = full_case.get('modality') or 'unknown'
            modality_set.add(mod_str.lower())

            if diagnosis and diagnosis != 'Pending Review':
                reviewed_analyses += 1
            else:
                pending_reviews += 1

            selectable_cases.append({
                'case_id': full_case['case_id'],
                'diagnosis': diagnosis,
                'modality': full_case['modality'],
                'created_at': full_case.get('created_at', ''),
                'image_path': full_case.get('image_path', ''),
                'findings': full_case.get('findings', []),
                'doctor_annotations': full_case.get('doctor_annotations', []),
                'assessment': full_case.get('assessment'),
                'recommendation': full_case.get('recommendation'),
            })

        return {
            "total_analyses": total_analyses,
            "reviewed_analyses": reviewed_analyses,
            "pending_reviews": pending_reviews,
            "modalities_covered": len(modality_set),
            # Legacy field kept for admin portal export
            "total_finalized_cases": reviewed_analyses,
            "distribution": {},
            "cases": selectable_cases,
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

def _build_training_samples(full_case: dict, image_filename: str) -> list:
    """
    Generate up to 2 LLaVA-format training samples from a single finalized case.

    Sample A — Direct Diagnosis (always generated if a final diagnosis exists):
      Teaches the model WHAT the finding is.

    Sample B — Spatial Grounding (only if doctor_annotations with notes exist):
      Teaches the model WHERE to look, using the specialist's annotated regions.
    """
    samples = []
    case_id = full_case.get('case_id', 'unknown')
    diagnosis = full_case.get('diagnosis', '').strip()
    assessment = full_case.get('assessment', '').strip() if full_case.get('assessment') else ''
    doctor_annotations = full_case.get('doctor_annotations') or []
    image_ref = f"images/{image_filename}"

    # ── Sample A: Direct Diagnosis ──────────────────────────────────────────
    if diagnosis and diagnosis != 'Pending Review':
        gpt_value = (
            f"Assessment: {assessment}. Final Diagnosis: {diagnosis}."
            if assessment
            else f"The final specialist-verified diagnosis is {diagnosis}."
        )
        samples.append({
            "id": f"{case_id}_diagnosis",
            "image": image_ref,
            "conversations": [
                {
                    "from": "human",
                    "value": "<image>\nBased on the visual evidence, what is the primary assessment and final diagnosis for this medical image?"
                },
                {
                    "from": "gpt",
                    "value": gpt_value
                }
            ]
        })

    # ── Sample B: Spatial Grounding ─────────────────────────────────────────
    # Only include annotations that have a meaningful note and at least x/y coords.
    grounding_annotations = [
        a for a in doctor_annotations
        if a.get('note', '').strip() and 'x' in a and 'y' in a
    ]
    if grounding_annotations:
        # Convert percentage-based coords (0.0–1.0) to a normalised 1000×1000 space
        # so the output is model-readable without knowing the original image resolution.
        region_parts = []
        for idx, ann in enumerate(grounding_annotations, start=1):
            note = ann['note'].strip()
            ann_type = ann.get('type', 'pin')
            x = round(ann['x'] * 1000)
            y = round(ann['y'] * 1000)

            if ann_type == 'box' and 'width' in ann and 'height' in ann:
                w = round(ann['width'] * 1000)
                h = round(ann['height'] * 1000)
                region_parts.append(
                    f"Region {idx} (bounding box [{x}, {y}, {x + w}, {y + h}]): '{note}'"
                )
            else:
                region_parts.append(
                    f"Region {idx} (point [{x}, {y}]): '{note}'"
                )

        gpt_grounding = "I have identified the following specialist-annotated regions of interest:\n" + "\n".join(region_parts)

        samples.append({
            "id": f"{case_id}_grounding",
            "image": image_ref,
            "conversations": [
                {
                    "from": "human",
                    "value": "<image>\nLocate and describe the specific areas of concern marked by the specialist."
                },
                {
                    "from": "gpt",
                    "value": gpt_grounding
                }
            ]
        })

    return samples


@app.get("/admin/dataset/export")
async def export_dataset():
    """Export finalized hospital cases as a dual-sample JSONL dataset for fine-tuning."""
    try:
        cases = await db_manager.get_all_hospital_cases_with_embeddings()

        import io
        import json
        output = io.StringIO()

        for case in cases:
            full_case = await db_manager.get_hospital_case_by_id(case['case_id'])
            if not full_case or full_case.get('diagnosis') == 'Pending Review':
                continue

            image_filename = os.path.basename(full_case.get('image_path', 'image.jpg'))
            for sample in _build_training_samples(full_case, image_filename):
                output.write(json.dumps(sample) + "\n")

        from fastapi.responses import StreamingResponse
        response = StreamingResponse(iter([output.getvalue()]), media_type="application/json-lines")
        response.headers["Content-Disposition"] = "attachment; filename=medgemma_finetune_data.jsonl"
        return response

    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

class ExportZipRequest(BaseModel):
    case_ids: List[str]

@app.post("/admin/dataset/export_zip")
async def export_dataset_zip(request: ExportZipRequest):
    """
    Export selected hospital cases as a ZIP containing:
      - images/          : raw image files
      - dataset.csv      : flat manifest (one row per case, for inspection)
      - conversations.jsonl : LLaVA-format training data (up to 2 samples per case)
    """
    try:
        import io
        import csv
        import zipfile
        from fastapi.responses import StreamingResponse

        zip_buffer = io.BytesIO()

        # CSV manifest (one row per case — unchanged from before)
        csv_buffer = io.StringIO()
        csv_writer = csv.writer(csv_buffer)
        csv_writer.writerow(["case_id", "image_filename", "modality", "findings", "doctor_annotations", "diagnosis", "sample_types"])

        # JSONL training samples (up to 2 per case)
        jsonl_buffer = io.StringIO()

        with zipfile.ZipFile(zip_buffer, "a", zipfile.ZIP_DEFLATED, False) as zip_file:
            for case_id in request.case_ids:
                full_case = await db_manager.get_hospital_case_by_id(case_id)
                if not full_case:
                    continue

                # ── Image ──────────────────────────────────────────────────
                image_path = full_case.get('image_path', '')
                image_filename = os.path.basename(image_path)
                if image_path and os.path.exists(image_path):
                    zip_file.write(image_path, f"images/{image_filename}")
                else:
                    image_filename = "MISSING_IMAGE"

                # ── Training samples ───────────────────────────────────────
                samples = _build_training_samples(full_case, image_filename)
                sample_types = ", ".join(s['id'].split('_')[-1] for s in samples)  # e.g. "diagnosis, grounding"
                for sample in samples:
                    jsonl_buffer.write(json.dumps(sample) + "\n")

                # ── CSV row ────────────────────────────────────────────────
                csv_writer.writerow([
                    full_case.get('case_id', ''),
                    image_filename,
                    full_case.get('modality', 'Unknown'),
                    json.dumps(full_case.get('findings', [])),
                    json.dumps(full_case.get('doctor_annotations', [])),
                    full_case.get('diagnosis', 'Unknown'),
                    sample_types,
                ])

            zip_file.writestr("dataset.csv", csv_buffer.getvalue())
            zip_file.writestr("conversations.jsonl", jsonl_buffer.getvalue())

        zip_buffer.seek(0)
        response = StreamingResponse(iter([zip_buffer.getvalue()]), media_type="application/zip")
        response.headers["Content-Disposition"] = "attachment; filename=clinico_dataset_export.zip"
        return response

    except Exception as e:
        import traceback
        traceback.print_exc()
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/scans")
async def get_all_scans():
    """Get all past scan analyses for the history list."""
    try:
        scans = await db_manager.get_all_scans()
        return {"scans": scans}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/lab-results/{patient_id}/trends/{test_type}")
async def get_lab_trends(patient_id: str, test_type: str):
    """Get lab result trends for a patient."""
    try:
        trends = await db_manager.get_lab_trends(patient_id, test_type)
        return {"trends": trends}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


# Model testing endpoint
@app.post("/test/transcribe")
async def test_transcription(audio: UploadFile = File(...)):
    """Test audio transcription (development only)."""
    try:
        audio_path = f"data/temp_{audio.filename}"
        with open(audio_path, "wb") as f:
            content = await audio.read()
            f.write(content)
        
        transcript = await model_manager.transcribe_audio(audio_path)
        
        # Clean up
        os.remove(audio_path)
        
        return {"transcript": transcript}
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/patients/{patient_id}/care-plan")
async def get_care_plan(patient_id: str):
    """Get the Universal Healing Curve / Care Plan data."""
    try:
        from services.care_plan_service import CarePlanService
        service = CarePlanService()
        return service.get_care_plan(patient_id)
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


if __name__ == "__main__":
    uvicorn.run(
        "main:app",
        host=os.getenv("HOST", "0.0.0.0"),
        port=int(os.getenv("PORT", 8000)),
        reload=True  # Development only
    )
