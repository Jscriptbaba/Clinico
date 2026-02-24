
"""
Genogram Tool: Extracts family history entities and relationships for graph architecture.
"""
import json
from typing import Dict
from models.model_manager import model_manager

GENOGRAM_PROMPT = """
You are a medical AI expert specialized in extracting family history for Genograms.
Analyze the following patient consultation transcript and extract all family members, their relationships, and medical conditions.

Transcript:
{transcript}

Return strictly a JSON object with this structure:
{{
  "nodes": [
    {{ "id": 1, "label": "Patient", "gender": "Male/Female/Other", "status": "Healthy/ConditionName" }},
    {{ "id": 2, "label": "Relation (e.g. Father)", "gender": "Male", "status": "Deceased - Heart Attack" }}
  ],
  "edges": [
    {{ "from": 1, "to": 2, "label": "Father" }} 
  ]
}}

Rules:
1. "Patient" is always ID 1.
2. Infer gender if possible (Father=Male, Mother=Female).
3. "status" should be a short medical summary or "Healthy" or "Deceased".
4. Do not include unrelated people (doctors, friends).
5. Only return the JSON.
"""

async def generate_genogram(state: Dict) -> Dict:
    """
    Extracts genogram nodes and edges from transcript.
    
    Args:
        state: Dict containing 'transcript'
        
    Returns:
        Updated state with 'genogram_data'
    """
    transcript = state.get('transcript', '')
    if not transcript:
        return {**state, 'genogram_data': {'nodes': [], 'edges': []}}
        
    try:
        # 1. Call LLM
        prompt = GENOGRAM_PROMPT.format(transcript=transcript)
        response = await model_manager.generate_text(prompt)
        
        # 2. Parse JSON
        genogram_data = {'nodes': [], 'edges': []}
        try:
            clean_response = response.replace("```json", "").replace("```", "").strip()
            genogram_data = json.loads(clean_response)
        except json.JSONDecodeError:
            # Fallback for partial JSON or plain text
            print(f"Genogram JSON Parse Error. Response: {response[:100]}...")
            # Try to find { }
            start = response.find('{')
            end = response.rfind('}')
            if start != -1 and end != -1:
                 import ast
                 try:
                    genogram_data = json.loads(response[start:end+1])
                 except:
                    pass

        return {
            **state,
            'genogram_data': genogram_data
        }

    except Exception as e:
        print(f"Genogram Extraction Failed: {e}")
        return {
            **state,
            'error': str(e),
            'genogram_data': {'nodes': [], 'edges': []}
        }
