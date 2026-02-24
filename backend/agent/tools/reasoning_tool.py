"""
Reasoning tool: Generates diagnostic recommendations using MedGemma.
"""
import json
from typing import Dict
from models.model_manager import model_manager


REASONING_PROMPT = """
You are a medical AI assistant providing diagnostic support to a physician.

Patient Information:
- Transcript: {transcript}
- Family History: {family_history}
- Lab Results: {lab_results}

Provide diagnostic reasoning and recommendations in the following format:

{{
  "differential_diagnoses": [
    {{
      "condition": "Diabetes Type 2",
      "probability": "high",
      "supporting_evidence": ["elevated fasting glucose", "family history", "symptoms of polyuria"],
      "recommended_next_steps": ["HbA1c test", "lifestyle counseling"]
    }}
  ],
  "red_flags": ["symptom requiring urgent attention"],
  "recommended_monitoring": ["follow-up in 2 weeks", "daily glucose monitoring"],
  "patient_education_points": ["diet modifications", "exercise recommendations"]
}}

Be thorough but concise. Focus on actionable insights.
"""


async def reason_diagnosis(state: Dict) -> Dict:
    """
    Generate diagnostic reasoning and recommendations.
    
    Args:
        state: Agent state with all patient data
        
    Returns:
        Updated state with diagnostic_report
    """
    transcript = state.get('transcript', '')
    family_history = state.get('family_history', {})
    lab_results = state.get('lab_results', [])
    
    if not transcript:
        return {
            **state,
            'diagnostic_report': {},
            'error': 'No transcript available for reasoning'
        }
    
    try:
        print("🧠 Generating SOAP Note...")
        
        # Use the specialized SOAP note generator from model_manager
        soap_note = await model_manager.generate_soap_note(transcript)
        
        print(f"✓ SOAP Note generated")
        
        return {
            **state,
            'diagnostic_report': soap_note, # This maps to soap_notes in main.py
            'processing_status': 'reasoning_complete'
        }
        
    except Exception as e:
        print(f"✗ SOAP generation failed: {str(e)}")
        return {
            **state,
            'diagnostic_report': {},
            'error': f'SOAP generation failed: {str(e)}'
        }
