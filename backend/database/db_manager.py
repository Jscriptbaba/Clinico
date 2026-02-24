"""
DatabaseManager: Handles all database operations for Clinico.
Uses SQLite for portability and ease of deployment.
"""
import os
import json
from typing import Dict, List, Optional
from datetime import datetime
from uuid import uuid4
from sqlalchemy import create_engine, text
from sqlalchemy.ext.asyncio import create_async_engine, AsyncSession, async_sessionmaker
from dotenv import load_dotenv

load_dotenv()


class DatabaseManager:
    """Manages database connections and operations (SQLite)."""
    
    def __init__(self):
        self.database_url = os.getenv('DATABASE_URL', 'sqlite+aiosqlite:///./clinico.db')
        self.engine = create_async_engine(self.database_url, echo=False)
        self.async_session = async_sessionmaker(self.engine, class_=AsyncSession, expire_on_commit=False)
        print(f"DatabaseManager initialized. Using SQLite: {self.database_url}")
    
    async def get_session(self) -> AsyncSession:
        """Get a new async database session."""
        async with self.async_session() as session:
            return session
    
    async def initialize_schema(self):
        """Initialize database schema from schema.sql."""
        schema_path = os.path.join(os.path.dirname(__file__), 'schema.sql')
        
        with open(schema_path, 'r') as f:
            schema_sql = f.read()
        
        # Split and execute each statement separately (SQLite requirement)
        statements = [s.strip() for s in schema_sql.split(';') if s.strip()]
        
        async with self.engine.begin() as conn:
            for statement in statements:
                if statement:
                    await conn.execute(text(statement))
        
        print("✓ Database schema initialized (SQLite)")

        # Ensure scans table exists (Manual migration for now)
        async with self.engine.begin() as conn:
            await conn.execute(text("""
                CREATE TABLE IF NOT EXISTS scans (
                    scan_id TEXT PRIMARY KEY,
                    patient_id TEXT,
                    image_path TEXT,
                    analysis TEXT,  -- JSON string
                    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
                    FOREIGN KEY(patient_id) REFERENCES patients(patient_id) ON DELETE CASCADE
                );
            """))
            await conn.execute(text("""
                CREATE TABLE IF NOT EXISTS hospital_cases (
                    case_id TEXT PRIMARY KEY,
                    title TEXT,
                    description TEXT,
                    image_path TEXT,
                    embedding BLOB,
                    diagnosis TEXT,
                    modality TEXT,
                    contributing_doctor TEXT,
                    findings TEXT,
                    doctor_annotations TEXT,
                    assessment TEXT,
                    recommendation TEXT,
                    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
                );
            """))
            # Add columns for existing DBs that were created before these columns existed
            for col in ['assessment', 'recommendation']:
                try:
                    await conn.execute(text(f"ALTER TABLE hospital_cases ADD COLUMN {col} TEXT"))
                except Exception:
                    pass  # Column already exists
    
    # Patient operations
    async def create_patient(self, data: Dict) -> str:
        """Create a new patient record."""
        async with self.async_session() as session:
            patient_id = str(uuid4())
            query = text("""
                INSERT INTO patients (patient_id, date_of_birth, blood_type, allergies, status)
                VALUES (:patient_id, :dob, :blood_type, :allergies, :status)
            """)
            
            await session.execute(query, {
                'patient_id': patient_id,
                'dob': data.get('date_of_birth'),
                'blood_type': data.get('blood_type'),
                'allergies': json.dumps(data.get('allergies', [])),  # JSON serialize
                'status': data.get('status', 'Stable')
            })
            await session.commit()
            return patient_id
    
    async def get_patient(self, patient_id: str) -> Optional[Dict]:
        """Get patient by ID."""
        async with self.async_session() as session:
            query = text("""
                SELECT patient_id, date_of_birth, blood_type, allergies, created_at, last_visit, status
                FROM patients
                WHERE patient_id = :patient_id
            """)
            result = await session.execute(query, {'patient_id': patient_id})
            row = result.fetchone()
            
            if row:
                return {
                    'patient_id': row[0],
                    'date_of_birth': row[1],
                    'blood_type': row[2],
                    'allergies': json.loads(row[3]) if row[3] else [],  # JSON deserialize
                    'created_at': row[4],
                    'last_visit': row[5],
                    'status': row[6]
                }
            return None

    async def update_patient_status(self, patient_id: str, status: str):
        """Update patient status."""
        async with self.async_session() as session:
            query = text("""
                UPDATE patients
                SET status = :status
                WHERE patient_id = :patient_id
            """)
            await session.execute(query, {'patient_id': patient_id, 'status': status})
            await session.commit()

    async def get_all_patients(self) -> List[Dict]:
        """Get all patients (for doctor portal)."""
        async with self.async_session() as session:
            query = text("""
                SELECT patient_id, date_of_birth, status, last_visit
                FROM patients
                ORDER BY 
                    CASE status
                        WHEN 'Critical' THEN 1
                        WHEN 'Moderate' THEN 2
                        WHEN 'Stable' THEN 3
                        ELSE 4
                    END,
                    last_visit DESC
            """)
            result = await session.execute(query)
            rows = result.fetchall()
            
            return [
                {
                    'patient_id': row[0],
                    'date_of_birth': row[1],
                    'status': row[2],
                    'last_visit': row[3]
                }
                for row in rows
            ]
    
    # Consultation operations
    async def create_consultation(self, patient_id: str, audio_path: str, consultation_type: str = 'consultation') -> str:
        """Create a new consultation record."""
        async with self.async_session() as session:
            consultation_id = str(uuid4())
            query = text("""
                INSERT INTO consultations (consultation_id, patient_id, audio_path, consultation_type, status)
                VALUES (:consultation_id, :patient_id, :audio_path, :consultation_type, 'pending')
            """)
            
            await session.execute(query, {
                'consultation_id': consultation_id,
                'patient_id': patient_id,
                'audio_path': audio_path,
                'consultation_type': consultation_type
            })
            await session.commit()
            return consultation_id
    
    async def update_consultation(self, consultation_id: str, data: Dict):
        """Update consultation with transcript, SOAP notes, etc."""
        async with self.async_session() as session:
            query = text("""
                UPDATE consultations
                SET transcript = :transcript,
                    soap_notes = :soap_notes,
                    doctor_notes = :doctor_notes,
                    status = 'complete'
                WHERE consultation_id = :consultation_id
            """)
            
            
            await session.execute(query, {
                'consultation_id': consultation_id,
                'transcript': data.get('transcript'),
                'soap_notes': json.dumps(data.get('soap_notes')) if data.get('soap_notes') else None,
                'doctor_notes': data.get('doctor_notes')
            })
            await session.commit()
            
    async def get_all_consultations(self, patient_id: Optional[str] = None, consultation_type: Optional[str] = None, include_transcript: bool = False) -> List[Dict]:
        """Get all consultations, optionally filtered by patient and/or consultation type."""
        async with self.async_session() as session:
            sql = """
                SELECT 
                    c.consultation_id, 
                    c.patient_id, 
                    c.created_at, 
                    c.status, 
                    c.transcript,
                    c.soap_notes,
                   c.consultation_type
                FROM consultations c
            """
            
            params = {}
            where_clauses = []
            if patient_id:
                where_clauses.append("c.patient_id = :patient_id")
                params['patient_id'] = patient_id
            if consultation_type:
                where_clauses.append("c.consultation_type = :consultation_type")
                params['consultation_type'] = consultation_type
            
            if where_clauses:
                sql += " WHERE " + " AND ".join(where_clauses)
                
            sql += " ORDER BY c.created_at DESC"
            
            query = text(sql)
            
            result = await session.execute(query, params)
            rows = result.fetchall()
            
            consultations = []
            for row in rows:
                c_data = {
                    'consultation_id': row[0],
                    'patient_id': row[1],
                    'created_at': row[2],
                    'status': row[3],
                    'soap_notes': json.loads(row[5]) if row[5] else None,
                    'consultation_type': row[6]
                }
                
                if include_transcript:
                    c_data['transcript'] = row[4] if row[4] else ''
                else:
                    c_data['transcript_snippet'] = (row[4][:100] + '...') if row[4] else ''
                    
                consultations.append(c_data)
                
            return consultations
    
    # Lab results operations
    async def add_lab_result(self, patient_id: str, data: Dict) -> str:
        """Add a new lab result."""
        async with self.async_session() as session:
            lab_id = str(uuid4())
            query = text("""
                INSERT INTO lab_results 
                (lab_id, patient_id, test_type, raw_image_path, structured_data, test_date)
                VALUES (:lab_id, :patient_id, :test_type, :image_path, :structured_data, :test_date)
            """)
            
            await session.execute(query, {
                'lab_id': lab_id,
                'patient_id': patient_id,
                'test_type': data['test_type'],
                'image_path': data.get('image_path'),
                'structured_data': json.dumps(data.get('structured_data')) if data.get('structured_data') else None,
                'test_date': data.get('test_date', datetime.now().date())
            })
            await session.commit()
            return lab_id
    
    async def get_patient_lab_results(self, patient_id: str) -> List[Dict]:
        """Get all lab results for a patient."""
        async with self.async_session() as session:
            query = text("""
                SELECT lab_id, test_type, test_date, structured_data, raw_image_path
                FROM lab_results
                WHERE patient_id = :patient_id
                ORDER BY test_date DESC
            """)
            
            result = await session.execute(query, {'patient_id': patient_id})
            rows = result.fetchall()
            
            return [
                {
                    'id': row[0],
                    'test_type': row[1],
                    'test_date': str(row[2]),
                    'data': json.loads(row[3]) if row[3] else {},
                    'image_path': row[4]
                }
                for row in rows
            ]

    async def get_lab_trends(self, patient_id: str, test_type: str) -> List[Dict]:
        """Get lab result trends for a patient."""
        async with self.async_session() as session:
            query = text("""
                SELECT test_date, structured_data
                FROM lab_results
                WHERE patient_id = :patient_id AND test_type = :test_type
                ORDER BY test_date ASC
            """)
            
            result = await session.execute(query, {
                'patient_id': patient_id,
                'test_type': test_type
            })
            results = result.fetchall()
            
            return [
                {
                    'test_date': str(row[0]),
                    'data': json.loads(row[1]) if row[1] else {}
                }
                for row in results
            ]
    
    # Case repository operations
    async def add_case(self, case_data: Dict) -> str:
        """Add a case to the repository."""
        async with self.async_session() as session:
            case_id = str(uuid4())
            query = text("""
                INSERT INTO case_repository
                (case_id, case_type, images, symptoms, diagnosis, treatment, outcome)
                VALUES (:case_id, :case_type, :images, :symptoms, :diagnosis, :treatment, :outcome)
            """)
            
            await session.execute(query, {
                'case_id': case_id,
                'case_type': case_data['case_type'],
                'images': json.dumps(case_data.get('images', [])),
                'symptoms': json.dumps(case_data.get('symptoms')) if case_data.get('symptoms') else None,
                'diagnosis': case_data.get('diagnosis'),
                'treatment': json.dumps(case_data.get('treatment')) if case_data.get('treatment') else None,
                'outcome': case_data.get('outcome')
            })
            await session.commit()
            return case_id
    
    async def get_cases_by_type(self, case_type: str) -> List[Dict]:
        """Get all cases of a specific type."""
        async with self.async_session() as session:
            query = text("""
                SELECT case_id, images, symptoms, diagnosis, treatment, outcome
                FROM case_repository
                WHERE case_type = :case_type
            """)
            
            result = await session.execute(query, {'case_type': case_type})
            results = result.fetchall()
            
            return [
                {
                    'case_id': row[0],
                    'images': json.loads(row[1]) if row[1] else [],
                    'symptoms': json.loads(row[2]) if row[2] else {},
                    'diagnosis': row[3],
                    'treatment': json.loads(row[4]) if row[4] else {},
                    'outcome': row[5]
                }
                for row in results
            ]
    
    # Agent request operations
    async def create_agent_request(self, consultation_id: str, request_data: Dict) -> str:
        """Create a new agent request for missing data."""
        async with self.async_session() as session:
            request_id = str(uuid4())
            query = text("""
                INSERT INTO agent_requests
                (request_id, consultation_id, request_type, request_details)
                VALUES (:request_id, :consultation_id, :request_type, :request_details)
            """)
            
            await session.execute(query, {
                'request_id': request_id,
                'consultation_id': consultation_id,
                'request_type': request_data['type'],
                'request_details': json.dumps(request_data.get('details')) if request_data.get('details') else None
            })
            await session.commit()
            return request_id
    
    async def fulfill_agent_request(self, request_id: str):
        """Mark an agent request as fulfilled."""
        async with self.async_session() as session:
            query = text("""
                UPDATE agent_requests
                SET status = 'fulfilled', fulfilled_at = CURRENT_TIMESTAMP
                WHERE request_id = :request_id
            """)
            await session.execute(query, {'request_id': request_id})
            await session.commit()

    async def save_family_history(self, patient_id: str, history_data: Dict) -> str:
        """Save extracted family history."""
        async with self.async_session() as session:
            history_id = str(uuid4())
            
            # Check if exists, update instead
            existing_query = text("SELECT history_id FROM family_history WHERE patient_id = :patient_id")
            existing = await session.execute(existing_query, {'patient_id': patient_id})
            row = existing.fetchone()
            
            if row:
                history_id = row[0]
                sql = """
                    UPDATE family_history 
                    SET extracted_data = :data, last_updated = CURRENT_TIMESTAMP
                    WHERE history_id = :id
                """
                params = {'id': history_id, 'data': json.dumps(history_data)}
            else:
                sql = """
                    INSERT INTO family_history (history_id, patient_id, extracted_data)
                    VALUES (:id, :pid, :data)
                """
                params = {'id': history_id, 'pid': patient_id, 'data': json.dumps(history_data)}
                
            await session.execute(text(sql), params)
            await session.commit()
            return history_id

    async def get_family_history(self, patient_id: str) -> Dict:
        """Get family history for a patient."""
        async with self.async_session() as session:
            sql = "SELECT extracted_data FROM family_history WHERE patient_id = :patient_id"
            result = await session.execute(text(sql), {'patient_id': patient_id})
            row = result.fetchone()
            
            if row and row[0]:
                try:
                    return json.loads(row[0])
                except json.JSONDecodeError:
                    return {}
            return {}

    # Respiratory Monitoring (HeAR)
    async def add_respiratory_monitoring(self, patient_id: str, audio_path: str, analysis: Dict) -> str:
        """Add respiratory monitoring record."""
        async with self.async_session() as session:
            monitoring_id = str(uuid4())
            sql = """
                INSERT INTO respiratory_monitoring 
                (monitoring_id, patient_id, audio_path, hear_analysis, disease_probability)
                VALUES (:id, :pid, :path, :analysis, :probs)
            """
            
            hear_analysis = json.dumps(analysis)
            disease_probs = json.dumps(analysis.get('diseases', {}))
            
            await session.execute(text(sql), {
                'id': monitoring_id,
                'pid': patient_id,
                'path': audio_path,
                'analysis': hear_analysis,
                'probs': disease_probs
            })
            await session.commit()
            return monitoring_id

    async def get_latest_respiratory_monitoring(self, patient_id: str) -> Optional[Dict]:
        """Get latest respiratory monitoring record."""
        async with self.async_session() as session:
            sql = """
                SELECT hear_analysis, recorded_at 
                FROM respiratory_monitoring 
                WHERE patient_id = :patient_id 
                ORDER BY recorded_at DESC 
                LIMIT 1
            """
            result = await session.execute(text(sql), {'patient_id': patient_id})
            row = result.fetchone()
            
            if row:
                try:
                    analysis = json.loads(row[0])
                    analysis['recorded_at'] = str(row[1])
                    return analysis
                except (json.JSONDecodeError, TypeError):
                    return None
            return None

    async def get_all_respiratory_monitoring(self, patient_id: str) -> List[Dict]:
        """Get all respiratory monitoring records for a patient."""
        async with self.async_session() as session:
            sql = """
                SELECT monitoring_id, hear_analysis, recorded_at 
                FROM respiratory_monitoring 
                WHERE patient_id = :patient_id 
                ORDER BY recorded_at DESC 
            """
            result = await session.execute(text(sql), {'patient_id': patient_id})
            rows = result.fetchall()
            
            history = []
            for row in rows:
                try:
                    analysis = json.loads(row[1])
                    if analysis: # Ensure analysis is not None
                         analysis['recorded_at'] = str(row[2])
                         analysis['id'] = row[0]
                         history.append(analysis)
                except (json.JSONDecodeError, TypeError):
                    continue
            return history

    async def add_scan(self, patient_id: str, image_path: str, analysis: Dict = None) -> str:
        """Add a new scan record."""
        async with self.async_session() as session:
            scan_id = str(uuid4())
            query = text("""
                INSERT INTO scans (scan_id, patient_id, image_path, analysis)
                VALUES (:scan_id, :patient_id, :image_path, :analysis)
            """)
            await session.execute(query, {
                'scan_id': scan_id,
                'patient_id': patient_id,
                'image_path': image_path,
                'analysis': json.dumps(analysis) if analysis else None
            })
            await session.commit()
            return scan_id

    async def get_patient_scans(self, patient_id: str) -> List[Dict]:
        """Get all scans for a patient."""
        async with self.async_session() as session:
            query = text("""
                SELECT scan_id, image_path, analysis, created_at
                FROM scans
                WHERE patient_id = :patient_id
                ORDER BY created_at DESC
            """)
            result = await session.execute(query, {'patient_id': patient_id})
            rows = result.fetchall()
            
            return [
                {
                    'id': row[0],
                    'image_path': row[1],
                    'analysis': json.loads(row[2]) if row[2] else {},
                    'created_at': str(row[3])
                }
                for row in rows
            ]

    async def get_all_scans(self) -> List[Dict]:
        """Get all scans across all patients (for scan history screen)."""
        async with self.async_session() as session:
            query = text("""
                SELECT scan_id, patient_id, image_path, analysis, created_at
                FROM scans
                ORDER BY created_at DESC
            """)
            result = await session.execute(query)
            rows = result.fetchall()
            
            return [
                {
                    'scan_id': row[0],
                    'patient_id': row[1],
                    'image_path': row[2],
                    'analysis': json.loads(row[3]) if row[3] else {},
                    'created_at': str(row[4])
                }
                for row in rows
            ]

    async def update_scan_analysis(self, scan_id: str, analysis: Dict):
        """Update analysis for a scan."""
        async with self.async_session() as session:
            query = text("""
                UPDATE scans
                SET analysis = :analysis
                WHERE scan_id = :scan_id
            """)
            await session.execute(query, {
                'scan_id': scan_id,
                'analysis': json.dumps(analysis)
            })
            await session.commit()

    async def get_scan(self, scan_id: str) -> Optional[Dict]:
        """Get a scan by ID."""
        async with self.async_session() as session:
            query = text("""
                SELECT scan_id, patient_id, image_path, analysis, created_at
                FROM scans
                WHERE scan_id = :scan_id
            """)
            result = await session.execute(query, {'scan_id': scan_id})
            row = result.fetchone()
            
            if row:
                return {
                    'scan_id': row[0],
                    'patient_id': row[1],
                    'image_path': row[2],
                    'analysis': json.loads(row[3]) if row[3] else None,
                    'created_at': row[4]
                }
            return None

    # Rare Case RAG (Vector Search)
    async def add_rare_case(self, title: str, description: str, image_path: str, embedding: bytes, diagnosis: str, citations: List[Dict] = None) -> str:
        """Add a rare case to the database."""
        async with self.async_session() as session:
            case_id = str(uuid4())
            sql = """
                INSERT INTO rare_cases (case_id, title, description, image_path, embedding, diagnosis, citations)
                VALUES (:id, :title, :desc, :path, :emb, :diag, :cites)
            """
            await session.execute(text(sql), {
                'id': case_id,
                'title': title,
                'desc': description,
                'path': image_path,
                'emb': embedding,
                'diag': diagnosis,
                'cites': json.dumps(citations) if citations else None
            })
            await session.commit()
            return case_id

    async def get_all_cases_with_embeddings(self) -> List[Dict]:
        """Fetch all case embeddings for search."""
        async with self.async_session() as session:
            sql = "SELECT case_id, embedding FROM rare_cases"
            result = await session.execute(text(sql))
            return [{'case_id': row[0], 'embedding': row[1]} for row in result.fetchall()]

    async def get_case_by_id(self, case_id: str) -> Optional[Dict]:
        """Fetch full case details by ID."""
        async with self.async_session() as session:
            sql = "SELECT case_id, title, description, image_path, diagnosis, created_at, citations FROM rare_cases WHERE case_id = :id"
            result = await session.execute(text(sql), {'id': case_id})
            row = result.fetchone()
            if row:
                return {
                    'case_id': row[0],
                    'title': row[1],
                    'description': row[2],
                    'image_path': row[3],
                    'diagnosis': row[4],
                    'created_at': str(row[5]),
                    'citations': json.loads(row[6]) if row[6] else []
                }
            return None

    # Hospital-wide Anonymized Case Repository
    async def add_hospital_case(self, title: str, description: str, image_path: str, embedding: bytes, diagnosis: str, modality: str = None, contributing_doctor: str = None, findings: List[Dict] = None, doctor_annotations: List[Dict] = None, assessment: str = None, recommendation: str = None) -> str:
        """Add an anonymized case to the hospital-wide repository."""
        async with self.async_session() as session:
            case_id = str(uuid4())
            sql = """
                INSERT INTO hospital_cases (case_id, title, description, image_path, embedding, diagnosis, modality, contributing_doctor, findings, doctor_annotations, assessment, recommendation)
                VALUES (:id, :title, :desc, :path, :emb, :diag, :modality, :doctor, :findings, :doctor_annotations, :assessment, :recommendation)
            """
            await session.execute(text(sql), {
                'id': case_id,
                'title': title,
                'desc': description,
                'path': image_path,
                'emb': embedding,
                'diag': diagnosis,
                'modality': modality,
                'doctor': contributing_doctor,
                'findings': json.dumps(findings) if findings else None,
                'doctor_annotations': json.dumps(doctor_annotations) if doctor_annotations else None,
                'assessment': assessment,
                'recommendation': recommendation,
            })
            await session.commit()
            return case_id

    async def get_all_hospital_cases_with_embeddings(self) -> List[Dict]:
        """Fetch all hospital case embeddings for RAG search."""
        async with self.async_session() as session:
            sql = "SELECT case_id, embedding, modality FROM hospital_cases WHERE embedding IS NOT NULL"
            result = await session.execute(text(sql))
            return [{'case_id': row[0], 'embedding': row[1], 'modality': row[2]} for row in result.fetchall()]

    async def get_hospital_case_by_id(self, case_id: str) -> Optional[Dict]:
        """Fetch full hospital case details by ID."""
        async with self.async_session() as session:
            sql = "SELECT case_id, title, description, image_path, diagnosis, modality, contributing_doctor, findings, doctor_annotations, created_at, assessment, recommendation FROM hospital_cases WHERE case_id = :id"
            result = await session.execute(text(sql), {'id': case_id})
            row = result.fetchone()
            if row:
                return {
                    'case_id': row[0],
                    'title': row[1],
                    'description': row[2],
                    'image_path': row[3],
                    'diagnosis': row[4],
                    'modality': row[5],
                    'contributing_doctor': row[6],
                    'findings': json.loads(row[7]) if row[7] else [],
                    'doctor_annotations': json.loads(row[8]) if row[8] else [],
                    'created_at': str(row[9]),
                    'assessment': row[10],
                    'recommendation': row[11],
                }
            return None


# Global instance
db_manager = DatabaseManager()
