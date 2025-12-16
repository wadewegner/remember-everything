"""
Formats extraction results into the structured .txt output schema.
"""

from datetime import datetime
from typing import Dict, Any


class OutputFormatter:
    """Formats extraction results into the PRD-defined text schema."""
    
    @staticmethod
    def format(
        timestamp_utc: str,
        display_id: str,
        image_file: str,
        extraction_result: Dict[str, Any],
        model_name: str,
        inference_duration_ms: float
    ) -> str:
        """
        Format extraction results into structured text output.
        
        Args:
            timestamp_utc: ISO8601 timestamp of capture
            display_id: Display identifier
            image_file: Original image file path in Spaces
            extraction_result: Dictionary from inference client
            model_name: Name of the model used
            inference_duration_ms: How long inference took
        
        Returns:
            Formatted text content matching PRD schema
        """
        processed_at = datetime.utcnow().isoformat() + 'Z'
        
        # Get the raw LLM output
        raw_content = extraction_result.get('raw_response', '')
        
        return f"""=== meta ===
timestamp_utc: {timestamp_utc}
display_id: {display_id}
image_file: {image_file}
model: {model_name}
duration_ms: {int(inference_duration_ms)}
processed_at: {processed_at}

=== content ===
{raw_content}
"""

