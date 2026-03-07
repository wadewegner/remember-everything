"""
OpenAI GPT-5.2 Vision client for image analysis.
Uses GPT-5.2 for processing screenshots.
"""

import os
import base64
import logging
import requests
from typing import Dict, Any

logger = logging.getLogger(__name__)


# Prompt for the vision model - optimized for search/retrieval
EXTRACTION_PROMPT = """Extract ALL visible text from this macOS screenshot for a search index.

IMPORTANT:
- Capture EVERY piece of text you can read - nothing is too small or unimportant
- Preserve context by noting WHERE text appears (e.g., "Browser tab:", "Slack message from John:", "Terminal output:", "Menu bar:", "Sidebar:")
- Include ALL names, IDs, timestamps, URLs, error messages, file paths, code snippets
- Do NOT summarize - extract verbatim text
- Structure your output naturally by location/context on screen

The output will be full-text indexed. Someone searching for any specific word, name, or ID must be able to find this document."""


class InferenceClient:
    """Client for OpenAI GPT-5.2 Vision API."""
    
    # OpenAI API endpoint
    OPENAI_ENDPOINT = "https://api.openai.com/v1/chat/completions"
    
    def __init__(self, api_key: str, model: str = "gpt-5.2-chat-latest", timeout_seconds: int = 60):
        """
        Initialize OpenAI client.
        
        Args:
            api_key: OpenAI API key
            model: Model identifier (default: gpt-5.2)
            timeout_seconds: Request timeout
        """
        self.api_key = api_key
        self.model_name = model
        self.timeout = timeout_seconds
        
        logger.info("Initialized OpenAI inference client with model: %s", model)
    
    @classmethod
    def from_env(cls) -> "InferenceClient":
        """Create client from environment variables."""
        api_key = os.environ.get('OPENAI_API_KEY', '')
        model = os.environ.get('OPENAI_MODEL', 'gpt-5.2-chat-latest')
        timeout = int(os.environ.get('OPENAI_TIMEOUT_SECONDS', '60'))
        
        if not api_key:
            raise ValueError("OPENAI_API_KEY must be set")
        
        return cls(api_key, model, timeout)
    
    def extract_context(self, image_data: bytes) -> Dict[str, Any]:
        """
        Send image to GPT-5.2 Vision and extract context.
        
        Args:
            image_data: Raw image bytes (JPEG)
        
        Returns:
            Dictionary with extracted fields
        """
        # Base64 encode the image
        image_b64 = base64.b64encode(image_data).decode('utf-8')
        
        # Build the request payload (OpenAI Vision format)
        payload = {
            "model": self.model_name,
            "messages": [
                {
                    "role": "user",
                    "content": [
                        {
                            "type": "text",
                            "text": EXTRACTION_PROMPT
                        },
                        {
                            "type": "image_url",
                            "image_url": {
                                "url": f"data:image/jpeg;base64,{image_b64}"
                            }
                        }
                    ]
                }
            ],
            "max_completion_tokens": 4096
        }
        
        headers = {
            "Authorization": f"Bearer {self.api_key}",
            "Content-Type": "application/json"
        }
        
        logger.info("Sending image to OpenAI %s", self.model_name)
        
        response = requests.post(
            self.OPENAI_ENDPOINT,
            headers=headers,
            json=payload,
            timeout=self.timeout
        )
        
        if response.status_code != 200:
            logger.error("OpenAI API error: %s - %s", response.status_code, response.text)
        
        response.raise_for_status()
        result = response.json()
        
        # Extract the model's response
        content = result.get('choices', [{}])[0].get('message', {}).get('content', '')
        
        logger.info("Received response from OpenAI (%d chars)", len(content))
        
        # Parse the structured response
        return self._parse_response(content)
    
    def _parse_response(self, content: str) -> Dict[str, Any]:
        """
        Return the raw model response without parsing.
        
        Args:
            content: Raw model response text
        
        Returns:
            Dictionary with raw_response field
        """
        return {'raw_response': content}
