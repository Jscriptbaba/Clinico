"""
Transcription tool: Converts consultation audio to text using MedASR.
"""
from typing import Dict
from models.model_manager import model_manager


async def transcribe_consultation(state: Dict) -> Dict:
    """
    Transcribe consultation audio to text.
    
    Args:
        state: Agent state containing audio_path
        
    Returns:
        Updated state with transcript
    """
    # If transcript already exists (e.g. from chat), skip transcription
    if state.get('transcript'):
        print(f"📄 Using existing transcript ({len(state['transcript'])} chars)")
        return state

    audio_path = state.get('audio_path')
    
    if not audio_path:
        return {**state, 'transcript': '', 'error': 'No audio path provided'}
    
    try:
        print(f"🎙️  Transcribing audio: {audio_path}")
        transcript = await model_manager.transcribe_audio(audio_path)
        
        print(f"✓ Transcription complete ({len(transcript)} characters)")
        
        return {
            **state,
            'transcript': transcript,
            'processing_status': 'transcription_complete'
        }
        
    except Exception as e:
        print(f"✗ Transcription failed: {str(e)}")
        return {
            **state,
            'transcript': '',
            'error': f'Transcription failed: {str(e)}'
        }
