"""
Diagnostic Agent: Intelligent workflow orchestration using LangGraph.
Combines reactive processing with proactive gap detection.
"""
from typing import Dict, TypedDict
from langgraph.graph import StateGraph, END

from .tools import (
    transcribe_consultation,
    extract_family_history,
    generate_genogram,
    parse_lab_report,
    check_diagnostic_completeness,
    check_diagnostic_completeness,
    reason_diagnosis
)
from models.model_manager import model_manager


class DiagnosticState(TypedDict, total=False):
    """State for the diagnostic agent workflow."""
    # Inputs
    patient_id: str
    consultation_id: str
    audio_path: str
    lab_image_path: str
    
    # Processing
    transcript: str
    family_history: Dict
    genogram_svg: str
    lab_results: list
    
    # Completeness
    is_complete: bool
    missing_data: list
    
    # Output
    diagnostic_report: Dict
    soap_note: Dict
    processing_status: str
    error: str


class DiagnosticAgent:
    """
    Intelligent diagnostic agent that autonomously processes consultations
    and proactively identifies missing data.
    """
    
    def __init__(self):
        self.workflow = self._build_workflow()
        print("✓ Diagnostic Agent initialized")
    
    def _build_workflow(self) -> StateGraph:
        """Build the LangGraph workflow."""
        workflow = StateGraph(DiagnosticState)
        
        # Add nodes
        workflow.add_node("transcribe", transcribe_consultation)
        workflow.add_node("extract_history", extract_family_history)
        workflow.add_node("generate_genogram", generate_genogram)
        workflow.add_node("parse_lab", parse_lab_report)
        workflow.add_node("check_completeness", check_diagnostic_completeness)
        workflow.add_node("reason", reason_diagnosis)
        workflow.add_node("generate_soap_note", generate_soap_note) # Added: Node for SOAP note
        
        # Define edges
        workflow.set_entry_point("transcribe")
        
        # Sequential processing
        workflow.add_edge("transcribe", "extract_history")
        workflow.add_edge("extract_history", "generate_genogram")
        workflow.add_edge("generate_genogram", "parse_lab")
        workflow.add_edge("parse_lab", "generate_soap_note") # Added: Link parse_lab to generate_soap_note
        workflow.add_edge("generate_soap_note", "check_completeness") # Added: Link generate_soap_note to check_completeness
        
        # Conditional: complete or request more data
        workflow.add_conditional_edges(
            "check_completeness",
            self._route_after_completeness,
            {
                "complete": "reason",
                "incomplete": "reason"  # Proceed to generate report even if data is missing
            }
        )
        
        workflow.add_edge("reason", END)
        
        return workflow.compile()
    
    def _route_after_completeness(self, state: DiagnosticState) -> str:
        """Route based on data completeness."""
        if state.get('is_complete', False):
            return "complete"
        else:
            return "incomplete"
    
    async def process_consultation(
        self,
        patient_id: str,
        consultation_id: str,
        audio_path: str,
        transcript: str = None,
        lab_image_path: str = None
    ) -> Dict:
        """
        Process a consultation through the agent workflow.
        
        Args:
            patient_id: Patient UUID
            consultation_id: Consultation UUID
            audio_path: Path to consultation audio
            transcript: Optional pre-existing transcript
            lab_image_path: Optional path to lab report image
            
        Returns:
            Final state with diagnostic report or missing data requests
        """
        print(f"\n🤖 Starting diagnostic agent for consultation {consultation_id}")
        
        initial_state = DiagnosticState(
            patient_id=patient_id,
            consultation_id=consultation_id,
            audio_path=audio_path,
            transcript=transcript if transcript else "",
            lab_image_path=lab_image_path
        )
        
        try:
            # Run the workflow
            final_state = await self.workflow.ainvoke(initial_state)
            
            # Check if complete
            if final_state.get('is_complete'):
                print("✓ Diagnostic workflow complete - Report generated")
                return {
                    'status': 'complete',
                    'diagnostic_report': final_state.get('diagnostic_report', {}),
                    'family_history': final_state.get('family_history', {}),
                    'genogram_svg': final_state.get('genogram_svg', ''),
                    'lab_results': final_state.get('lab_results', [])
                }
            else:
                print("⚠️  Diagnostic workflow incomplete - Missing data detected")
                return {
                    'status': 'incomplete',
                    'missing_data': final_state.get('missing_data', []),
                    'partial_results': {
                        'transcript': final_state.get('transcript', ''),
                        'family_history': final_state.get('family_history', {}),
                        'genogram_svg': final_state.get('genogram_svg', '')
                    }
                }
        
        except Exception as e:
            print(f"✗ Agent workflow failed: {str(e)}")
            return {
                'status': 'error',
                'error': str(e)
            }
    
    async def process_additional_data(
        self,
        consultation_id: str,
        previous_state: Dict,
        new_lab_path: str = None
    ) -> Dict:
        """
        Process additional data (e.g., newly uploaded lab results).
        
        Args:
            consultation_id: Consultation UUID
            previous_state: Previous agent state
            new_lab_path: Path to new lab report
            
        Returns:
            Updated diagnostic report
        """
        print(f"\n🤖 Processing additional data for consultation {consultation_id}")
        
        # Update state with new data
        updated_state = {
            **previous_state,
            'lab_image_path': new_lab_path
        }
        
        # Re-run from lab parsing onward
        # (In a full implementation, you'd resume from the specific node)
        return await self.process_consultation(
            patient_id=updated_state['patient_id'],
            consultation_id=consultation_id,
            audio_path=updated_state['audio_path'],
            lab_image_path=new_lab_path
        )


async def generate_soap_note(state: DiagnosticState) -> DiagnosticState:
    """Generate SOAP note from transcript and context."""
    print("  - Generating SOAP Note...")
    
    transcript = state.get("transcript", "")
    if not transcript:
        return {"soap_note": {}}
        
    # Context Injection
    context_data = {
        "lab_results": state.get("lab_results", []),
        "family_history": state.get("family_history", {})
    }
    
    try:
        soap = await model_manager.generate_soap_note(transcript, context_data=context_data)
        return {"soap_note": soap}
    except Exception as e:
        print(f"Error generating SOAP: {e}")
        return {"soap_note": {"error": str(e)}}


# Global agent instance
diagnostic_agent = DiagnosticAgent()
