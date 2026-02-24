# Clinico

**Privacy-first, offline-capable medical AI ecosystem for the MedGemma Impact Challenge**

## Overview

Clinico turns a patient's mobile phone into a diagnostic sensor and a doctor's local computer into a powerful Edge AI server. Built with Google's Health AI Developer Foundations (HAI-DEF) models.

### Core Architecture

- **Patient App** (Mobile): Lightweight data capture - audio, photos, lab scans
- **Doctor App** (macOS): Edge AI server running MedGemma, MedASR, HeAR, MedSigLIP locally
- **Intelligent Agent**: Autonomous diagnostic workflow with proactive gap detection

## Features

### Cluster 1: Diagnostic Memory System
- **AI Scribe**: Real-time SOAP notes from consultations (MedASR + MedGemma)
- **Family Risk Genogram**: Auto-extracted from conversations
- **Smart Lab Parser**: OCR lab reports → structured data + trend graphs

### Cluster 2: Remote Patient Monitoring
- **Lung Gauge**: HeAR analysis of respiratory audio
- **Wound Healing Analyzer**: Track healing progression with computer vision

### Cluster 3: Rare Case Network
- **MedSigLIP RAG**: Find similar historical cases for rare diagnoses
- **Ethical Data Loop**: Auto-anonymize cases for training data

## Quick Start

### 1. Environment Setup

Follow the detailed [setup.md](.gemini/antigravity/brain/f194cd2e-68e7-4fbd-b69e-4ae36bf3b696/setup.md) guide.

**Quick version:**
```bash
# Create Python environment
python3.11 -m venv venv
source venv/bin/activate

# Install dependencies
cd backend
pip install -r requirements.txt

# Initialize database
createdb clinico_db
psql clinico_db < database/schema.sql

# Download HAI-DEF models (see setup.md)
```

### 2. Run Backend

```bash
cd backend
python main.py
# Server runs at http://localhost:8000
```

### 3. Run Doctor App

```bash
cd clinico_doctor
flutter run -d macos
```

### 4. Run Patient App

```bash
cd clinico_patient
flutter run -d "iPhone 15 Pro"  # or your device
```

## Project Structure

```
Clinico/
├── models/                    # HAI-DEF models (~30GB)
│   ├── medgemma-1.5-4b/
│   ├── medasr/
│   ├── hear/
│   └── medsigLIP/
├── backend/                   # Python FastAPI server
│   ├── models/               # Model manager
│   ├── agent/                # Diagnostic agent + tools
│   ├── database/             # Database operations
│   ├── rag/                  # Vector store for RAG
│   └── api/                  # REST/WebSocket endpoints
├── clinico_doctor/           # Flutter macOS app
└── clinico_patient/          # Flutter mobile app
```

## Documentation

- **[task.md](.gemini/antigravity/brain/f194cd2e-68e7-4fbd-b69e-4ae36bf3b696/task.md)**: Complete task breakdown
- **[implementation_plan.md](.gemini/antigravity/brain/f194cd2e-68e7-4fbd-b69e-4ae36bf3b696/implementation_plan.md)**: Technical architecture
- **[setup.md](.gemini/antigravity/brain/f194cd2e-68e7-4fbd-b69e-4ae36bf3b696/setup.md)**: Environment setup guide

## Tech Stack

- **Models**: MedGemma 1.5, MedASR, HeAR, MedSigLIP (local inference)
- **Agent**: LangGraph for intelligent workflow orchestration
- **Backend**: FastAPI + Python + PostgreSQL
- **Apps**: Flutter (macOS + iOS/Android)
- **RAG**: ChromaDB for vector similarity search

## License

MIT License - Built for the MedGemma Impact Challenge

## Acknowledgments

Built with Google's Health AI Developer Foundations (HAI-DEF) models.
