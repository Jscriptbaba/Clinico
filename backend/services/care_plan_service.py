
from datetime import datetime, timedelta
from typing import Dict, List

class CarePlanService:
    """
    Service to calculate "Universal Healing Curve" scores.
    Normalizes diverse data (pain, mobility, adherence) into a 0-100% recovery score.
    """

    def get_care_plan(self, patient_id: str) -> Dict:
        # Mock logic for demo purposes. 
        # In a real app, this would fetch from DB.
        
        # Determine "Day X" of recovery based on patient ID hash or similar consistency
        day_of_recovery = (hash(patient_id) % 14) + 1 # Day 1 to 14
        
        # Base expected recovery: Linear 10% per day for 10 days
        expected_score = min(100, day_of_recovery * 10)
        
        # Actual score modifiers (Mock)
        pain_level = (hash(patient_id) % 4) + 1 # 1 to 4 (Low pain)
        mobility_score = 10 # Walking
        if day_of_recovery < 3:
            mobility_score = 5 # Bedridden initially
            
        # Calculate Actual Score
        # Base matches expected, but penalized by pain > 3
        actual_score = expected_score
        if pain_level > 3:
            actual_score -= 10
        
        # Status
        status = "On Track"
        if actual_score < expected_score - 15:
            status = "Behind Schedule"
        elif actual_score > expected_score + 5:
             status = "Ahead of Schedule"

        return {
            "patient_id": patient_id,
            "day_of_recovery": day_of_recovery,
            "healing_status": {
                "current_score": actual_score,
                "expected_score": expected_score,
                "status": status,
                "pain_level": pain_level,
                "mobility": "Walking" if mobility_score > 8 else "Bedridden"
            },
            "next_action": {
                "title": "Schedule PT Session" if status == "Behind Schedule" else "Continue Home Exercises",
                "type": "appointment" if status == "Behind Schedule" else "instruction"
            },
            "adherence": 85 # Mock adherence %
        }
