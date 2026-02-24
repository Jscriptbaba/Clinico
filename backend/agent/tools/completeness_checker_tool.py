"""
Completeness Checker tool: Analyzes if sufficient data exists for diagnosis.
"""
import json
from typing import Dict, List
from models.model_manager import model_manager


COMPLETENESS_PROMPT = """
You are a medical AI assistant. Analyze this patient data and determine if sufficient information exists for diagnosis.

Transcript:
{transcript}

Family History:
{family_history}

Lab Results:
{lab_results}

Based on the chief complaint and symptoms mentioned, determine:
1. What additional tests or data are needed for proper diagnosis?
2. Are there any critical missing pieces of information?
3. What is the priority of each missing item?

Return as JSON:
{{
  "is_complete": true/false,
  "missing_data": [
    {{
      "type": "lab_test",
      "name": "Lipid Panel",
      "reason": "Patient mentioned chest pain and family history of heart disease",
      "priority": "high"
    }}
  ],
  "confidence": 0.85
}}

If data is complete, return empty missing_data array and is_complete: true.
"""


async def check_diagnostic_completeness(state: Dict) -> Dict:
    """
    Check if sufficient data exists for diagnosis and identify gaps.
    
    Args:
        state: Agent state with transcript, family_history, lab_results
        
    Returns:
        Updated state with missing_data and is_complete flag
    """
    transcript = state.get('transcript', '')
    family_history = state.get('family_history', {})
    lab_results = state.get('lab_results', [])
    
    if not transcript:
        return {
            **state,
            'is_complete': False,
            'missing_data': [{'type': 'consultation', 'name': 'Patient consultation', 'priority': 'critical'}]
        }
    
    try:
        print("🔍 Checking diagnostic completeness...")
        
        prompt = COMPLETENESS_PROMPT.format(
            transcript=transcript[:500],  # Limit size
            family_history=json.dumps(family_history, indent=2)[:300],
            lab_results=json.dumps(lab_results, indent=2)[:300]
        )
        
        response = await model_manager.generate_text(prompt)
        
        # Parse JSON response
        try:
            completeness_data = json.loads(response)
        except json.JSONDecodeError:
            start_idx = response.find('{')
            end_idx = response.rfind('}')
            if start_idx != -1 and end_idx != -1:
                json_str = response[start_idx:end_idx+1]
                completeness_data = json.loads(json_str)
            else:
                completeness_data = {'is_complete': True, 'missing_data': [], 'confidence': 0.5}
        
        is_complete = completeness_data.get('is_complete', True)
        missing_data = completeness_data.get('missing_data', [])
        
        print(f"✓ Completeness check: {'Complete' if is_complete else f'{len(missing_data)} items missing'}")
        
        return {
            **state,
            'is_complete': is_complete,
            'missing_data': missing_data,
            'processing_status': 'completeness_checked'
        }
        
    except Exception as e:
        print(f"✗ Completeness check failed: {str(e)}")
        return {
            **state,
            'is_complete': False,
            'missing_data': [],
            'error': f'Completeness check failed: {str(e)}'
        }
