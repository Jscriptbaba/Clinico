"""
Lab Parser tool: Extracts structured data from lab report images.
"""
import json
from typing import Dict
from models.model_manager import model_manager


LAB_PARSER_PROMPT = """
You are a medical AI assistant. Extract structured data from this lab report transcript.

Lab Report Text:
{transcript}

Extract all test results with their values and reference ranges. Return as JSON:
{{
  "test_type": "Complete Blood Count" or "Lipid Panel" etc.,
  "test_date": "YYYY-MM-DD",
  "results": [
    {{
      "test_name": "Hemoglobin",
      "value": 14.5,
      "unit": "g/dL",
      "reference_range": "13.5-17.5",
      "status": "normal" or "high" or "low"
    }}
  ]
}}
"""


async def parse_lab_report(state: Dict) -> Dict:
    """
    Parse lab report image and extract structured data.
    
    Args:
        state: Agent state containing lab_image_path
        
    Returns:
        Updated state with lab_results
    """
    lab_image_path = state.get('lab_image_path')
    
    if not lab_image_path:
        return {**state, 'lab_results': []}
    
    try:
        print(f"🔬 Parsing lab report: {lab_image_path}")
        
        # Step 1: OCR the lab report
        try:
            import pytesseract
            import cv2
            import numpy as np
            
            # Load and preprocess image
            image = cv2.imread(lab_image_path)
            if image is None:
                 raise FileNotFoundError(f"Could not load image at {lab_image_path}")
                 
            gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
            
            # Apply thresholding to preprocess the image
            gray = cv2.threshold(gray, 0, 255, cv2.THRESH_BINARY | cv2.THRESH_OTSU)[1]
            
            ocr_text = pytesseract.image_to_string(gray)
            print(f"Extracted {len(ocr_text)} characters from lab report")
            
        except ImportError:
            print("Warning: OCR dependencies missing. Falling back to mock text.")
            ocr_text = "Sample Lab Report\n(OCR Failed)\nHemoglobin: 14.5 g/dL (13.5-17.5)"
            print(f"OCR Error: {e}")
            ocr_text = "Sample Lab Report\n(OCR Failed)"

        # Step 2: Use MedGemma to structure the OCR text
        prompt = LAB_PARSER_PROMPT.format(transcript=ocr_text)
        
        # Access the model_manager singleton directly or via import if needed
        # In this specific file, 'model_manager' is already imported at the top
        response = await model_manager.generate_text(prompt)
        
        # Parse JSON response
        try:
            # Clean up response if it contains markdown code blocks
            clean_response = response.replace("```json", "").replace("```", "").strip()
            lab_data = json.loads(clean_response)
        except json.JSONDecodeError:
            start_idx = response.find('{')
            end_idx = response.rfind('}')
            if start_idx != -1 and end_idx != -1:
                json_str = response[start_idx:end_idx+1]
                lab_data = json.loads(json_str)
            else:
                lab_data = {'test_type': 'Unknown', 'results': []}
        
        # Add to existing lab results
        current_results = state.get('lab_results', [])
        current_results.append(lab_data)
        
        print(f"✓ Lab report parsed ({len(lab_data.get('results', []))} tests)")
        
        return {
            **state,
            'lab_results': current_results,
            'processing_status': 'lab_parsed'
        }
        
    except Exception as e:
        print(f"✗ Lab parsing failed: {str(e)}")
        return {
            **state,
            'error': f'Lab parsing failed: {str(e)}'
        }
