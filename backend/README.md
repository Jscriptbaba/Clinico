# Clinico Backend

Backend server for the Clinico medical AI system.

## Quick Start

### 1. Create Virtual Environment
```bash
python3.11 -m venv venv
source venv/bin/activate
```

### 2. Install Dependencies
```bash
pip install -r requirements.txt
```

### 3. Initialize Database (SQLite - Automatic)
The database file (`clinico.db`) will be created automatically when you first run the server.

Optionally, you can manually initialize it:
```bash
python -c "import asyncio; from database.db_manager import db_manager; asyncio.run(db_manager.initialize_schema())"
```

### 4. Configure Environment
Edit `.env` and add your Gemini API key:
```
GOOGLE_API_KEY=your_actual_api_key_here
```

### 5. Test Setup
```bash
python test_setup.py
```

### 6. Run Server
```bash
python main.py
# Server will run at http://localhost:8000
```

## API Endpoints

- `GET /health` - Health check
- `POST /patients` - Create patient
- `GET /patients/{patient_id}` - Get patient
- `POST /consultations` - Upload consultation audio
- `POST /lab-results/{patient_id}` - Upload lab result image
- `GET /lab-results/{patient_id}/trends/{test_type}` - Get lab trends

## Testing

Visit http://localhost:8000/docs for interactive API documentation.
