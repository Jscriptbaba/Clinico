-- Clinico Database Schema
-- SQLite Compatible

-- Patients table
CREATE TABLE IF NOT EXISTS patients (
    patient_id TEXT PRIMARY KEY,
    name_encrypted BLOB,
    date_of_birth DATE,
    blood_type TEXT,
    allergies TEXT,  -- JSON string array
    status TEXT DEFAULT 'Stable',  -- Critical, Moderate, Stable
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    last_visit DATETIME
);

-- Consultations table
CREATE TABLE IF NOT EXISTS consultations (
    consultation_id TEXT PRIMARY KEY,
    patient_id TEXT REFERENCES patients(patient_id) ON DELETE CASCADE,
    audio_path TEXT,
    transcript TEXT,
    soap_notes TEXT,  -- JSON string
    consultation_type TEXT DEFAULT 'consultation',  -- 'pre_consultation' (remote) or 'consultation' (in-person)
    status TEXT DEFAULT 'pending',
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    doctor_notes TEXT
);

-- Family history table
CREATE TABLE IF NOT EXISTS family_history (
    history_id TEXT PRIMARY KEY,
    patient_id TEXT REFERENCES patients(patient_id) ON DELETE CASCADE,
    extracted_data TEXT,  -- JSON string
    genogram_svg TEXT,
    last_updated DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Lab results table
CREATE TABLE IF NOT EXISTS lab_results (
    lab_id TEXT PRIMARY KEY,
    patient_id TEXT REFERENCES patients(patient_id) ON DELETE CASCADE,
    test_type TEXT,
    raw_image_path TEXT,
    structured_data TEXT,  -- JSON string
    test_date DATE,
    uploaded_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_patient_test ON lab_results(patient_id, test_type, test_date);

-- Wound tracking table
CREATE TABLE IF NOT EXISTS wound_tracking (
    tracking_id TEXT PRIMARY KEY,
    patient_id TEXT REFERENCES patients(patient_id) ON DELETE CASCADE,
    image_path TEXT,
    healing_score REAL,
    analysis TEXT,  -- JSON string
    captured_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Respiratory monitoring table
CREATE TABLE IF NOT EXISTS respiratory_monitoring (
    monitoring_id TEXT PRIMARY KEY,
    patient_id TEXT REFERENCES patients(patient_id) ON DELETE CASCADE,
    audio_path TEXT,
    hear_analysis TEXT,  -- JSON string
    disease_probability TEXT,  -- JSON string
    recorded_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Case repository table (Legacy/Alternative?)
CREATE TABLE IF NOT EXISTS case_repository (
    case_id TEXT PRIMARY KEY,
    case_type TEXT,
    images TEXT,  -- JSON string array
    image_embeddings TEXT,  -- JSON string array of arrays
    symptoms TEXT,  -- JSON string
    diagnosis TEXT,
    treatment TEXT,  -- JSON string
    outcome TEXT,
    anonymized INTEGER DEFAULT 0,  -- SQLite uses 0/1 for boolean
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_case_type ON case_repository(case_type);

-- Rare Cases table (for RAG - legacy/seeded)
CREATE TABLE IF NOT EXISTS rare_cases (
    case_id TEXT PRIMARY KEY,
    title TEXT,
    description TEXT,
    image_path TEXT,
    embedding BLOB,
    diagnosis TEXT,
    citations TEXT, -- JSON string
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Hospital-wide Anonymized Case Repository (populated by doctors on finalize)
CREATE TABLE IF NOT EXISTS hospital_cases (
    case_id TEXT PRIMARY KEY,
    title TEXT,
    description TEXT,
    image_path TEXT,
    embedding BLOB,
    diagnosis TEXT,
    modality TEXT,
    contributing_doctor TEXT,
    findings TEXT,  -- JSON string
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Agent requests table (for tracking missing data requests)
CREATE TABLE IF NOT EXISTS agent_requests (
    request_id TEXT PRIMARY KEY,
    consultation_id TEXT REFERENCES consultations(consultation_id) ON DELETE CASCADE,
    request_type TEXT,
    request_details TEXT,  -- JSON string
    status TEXT DEFAULT 'pending',
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    fulfilled_at DATETIME
);

CREATE INDEX IF NOT EXISTS idx_request_status ON agent_requests(status, created_at);
