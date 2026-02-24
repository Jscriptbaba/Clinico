"""
Family History Extraction tool: Extracts family medical history from transcript.
"""
import json
from typing import Dict
from models.model_manager import model_manager


FAMILY_HISTORY_PROMPT = """
You are a medical AI assistant. Extract family medical history from the consultation transcript.

Transcript:
{transcript}

Extract the following information:
1. Family members mentioned (father, mother, siblings, grandparents, etc.)
2. Medical conditions for each family member
3. Age of onset (if mentioned)
4. Current status (alive, deceased, remission, etc.)

Return the information as a structured JSON object with this format:
{{
  "family_members": [
    {{
      "relation": "father",
      "conditions": ["diabetes type 2", "hypertension"],
      "age_of_onset": {{"diabetes": 55, "hypertension": 50}},
      "status": "alive"
    }}
  ],
  "significant_patterns": ["diabetes in paternal line", "cardiovascular disease"]
}}

If no family history is mentioned, return an empty family_members array.
"""


async def extract_family_history(state: Dict) -> Dict:
    """
    Extract family medical history from consultation transcript.
    
    Args:
        state: Agent state containing transcript
        
    Returns:
        Updated state with family_history
    """
    transcript = state.get('transcript', '')
    
    if not transcript:
        return {**state, 'family_history': {}}
    
    try:
        print("👨‍👩‍👧‍👦 Extracting family history...")
        
        prompt = FAMILY_HISTORY_PROMPT.format(transcript=transcript)
        response = await model_manager.generate_text(prompt)
        
        # Try to parse JSON response
        try:
            family_history = json.loads(response)
        except json.JSONDecodeError:
            # If MedGemma doesn't return pure JSON, extract it
            # Look for JSON block in response
            start_idx = response.find('{')
            end_idx = response.rfind('}')
            if start_idx != -1 and end_idx != -1:
                json_str = response[start_idx:end_idx+1]
                family_history = json.loads(json_str)
            else:
                family_history = {'family_members': [], 'significant_patterns': []}
        
        print(f"✓ Family history extracted ({len(family_history.get('family_members', []))} members)")
        
        return {
            **state,
            'family_history': family_history,
            'processing_status': 'family_history_extracted'
        }
        
    except Exception as e:
        print(f"✗ Family history extraction failed: {str(e)}")
        return {
            **state,
            'family_history': {},
            'error': f'Family history extraction failed: {str(e)}'
        }
