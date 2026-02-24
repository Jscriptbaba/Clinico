# Clinico
Privacy-first, offline-capable medical imaging AI for radiologists — built for the MedGemma Impact Challenge**

# Overview
Clinico runs entirely on-device on Apple Silicon Macs. No cloud. No data leaves the machine. A radiologist uploads an X-ray, MedGemma generates structured clinical findings, the doctor annotates and reviews, and a complete clinical report is ready in under 2 minutes. Every reviewed case can be exported as a clean, anonymized training dataset — closing the loop between clinical use and model improvement.

Built with Google's Health AI Developer Foundations (HAI-DEF) models.

---

# Core Architecture

[X-Ray Input] → [MedSigLIP — Validation & RAG] → [MedGemma — Findings & Reasoning]
                                                          ↓
                                              [Doctor Review & Annotation]
                                                          ↓
                                ┌─────────────────────────────────────────┐
                                │                                         │
                        [Clinical Report]                  [Anonymized Training Dataset]

# Two Problems. One Platform.

1. Report Generation Speed**
MedGemma analyzes the X-ray and produces structured findings, observations, and an assessment. The doctor adds annotations directly on the image, writes their final diagnosis, and exports a complete clinical report — in a fraction of the time.

2. The Black Box Problem**
Every reviewed case generates a clean, anonymized training dataset — including image, clinical findings, doctor diagnosis, and bounding box coordinates from annotations. This structured data can train the next generation of medical imaging models, turning every radiologist into a contributor to better AI.

---

# Features

# AI-Powered Report Generation
- MedGemma analyzes uploaded X-rays and returns structured findings, observations, and clinical assessment
- MedSigLIP validates findings via similarity search against historical cases (RAG)
- Doctor reviews, annotates the image, and adds final diagnosis
- One-click clinical report generation — ready to copy or share

# Doctor Annotation Tools
- Draw directly on X-ray images
- Annotations captured as coordinates for downstream training data use

# Ethical Data Export
- All patient data automatically stripped before export
- Exported dataset includes: image, findings, diagnosis, annotation coordinates
- Structured format ready for fine-tuning medical imaging models

---

# Tech Stack

| Layer | Technology |
|---|---|
| AI Models | MedGemma (findings & reasoning), MedSigLIP (validation & RAG) |
| Backend | Python, FastAPI, SQLite |
| Frontend | Flutter (native macOS) |
| Inference | Local edge inference — optimized for Apple Silicon (M-series) |
| Privacy | Fully offline — no data leaves the device |

---

# Quick Start

# Requirements
- macOS (Apple Silicon — M1/M2/M3/M4)
- Python 3.11+
- Flutter SDK

# 1. Environment Setup

# Clone the repo
git clone https://github.com/your-repo/clinico.git
cd clinico

# Create Python environment
python3.11 -m venv venv
source venv/bin/activate

# Install dependencies
cd backend
pip install -r requirements.txt

# Initialize database
python database/init_db.py


# 2. Download HAI-DEF Models

Models required: MedGemma, MedSigLIP

# 3. Run Backend

cd backend
python main.py
# Server runs at http://localhost:8000

# 4. Run Doctor App
cd frontend/doctor_portal
flutter run -d macos

---

# Project Structure

Clinico/
├── models/                    # HAI-DEF models — place downloaded models here
│   ├── medgemma/
│   └── medsigLIP/
├── backend/                   # Python FastAPI server
│   ├── agent/                # Diagnostic reasoning pipeline
│   ├── data/                 # Data utilities
│   ├── database/             # SQLite operations
│   ├── models/               # Model manager (references ../models/)
│   ├── services/             # Business logic & inference services
│   ├── clinico.db            # SQLite database
│   ├── main.py               # FastAPI entry point
│   ├── requirements.txt      # Python dependencies
│   └── setup_models.sh       # Model download helper script
└── frontend/doctor_portal/   # Flutter macOS app
    ├── lib/                  # Dart application code
    ├── macos/                # macOS platform config
    ├── assets/               # Static assets
    └── pubspec.yaml          # Flutter dependencies


---

# Why Local Edge Inference?

Medical imaging data is among the most sensitive data that exists. Clinico never sends patient data to an external server. Everything — model inference, storage, export — happens on the doctor's machine. Apple Silicon's unified memory architecture makes this practical without sacrificing performance.

---

# License
MIT License — Built for the MedGemma Impact Challenge

# Acknowledgments
Built with Google's Health AI Developer Foundations (HAI-DEF) models: MedGemma and MedSigLIP.
