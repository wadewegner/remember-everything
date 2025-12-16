"""
Trigger Knowledge Base reindexing via DigitalOcean GenAI API.
Runs hourly to ensure the KB stays in sync with processed files.
"""

import os
import logging
import requests
from datetime import datetime

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)


def main(args):
    """
    Trigger a reindex job for the DigitalOcean GenAI Knowledge Base.
    
    Required environment variables:
    - DO_API_TOKEN: DigitalOcean API token
    - DO_KB_ID: Knowledge Base ID to reindex
    """
    start_time = datetime.utcnow()
    logger.info("Reindex function invoked at %s", start_time.isoformat())
    
    # Get configuration from environment
    api_token = os.environ.get('DO_API_TOKEN', '')
    kb_id = os.environ.get('DO_KB_ID', '')
    
    if not api_token:
        logger.error("DO_API_TOKEN not configured")
        return {
            "statusCode": 500,
            "body": {"error": "DO_API_TOKEN not configured"}
        }
    
    if not kb_id:
        logger.error("DO_KB_ID not configured")
        return {
            "statusCode": 500,
            "body": {"error": "DO_KB_ID not configured"}
        }
    
    # DigitalOcean GenAI API endpoint for creating indexing jobs
    url = "https://api.digitalocean.com/v2/gen-ai/indexing_jobs"
    
    headers = {
        "Authorization": f"Bearer {api_token}",
        "Content-Type": "application/json"
    }
    
    # Request body - omit data_source_uuids to reindex all data sources
    payload = {
        "knowledge_base_uuid": kb_id
    }
    
    try:
        logger.info("Triggering reindex for Knowledge Base: %s", kb_id)
        logger.info("POST %s", url)
        logger.info("Payload: %s", payload)
        
        response = requests.post(
            url,
            headers=headers,
            json=payload,
            timeout=30
        )
        
        logger.info("Response status: %d", response.status_code)
        logger.info("Response body: %s", response.text[:500] if response.text else "(empty)")
        
        if response.status_code in [200, 201, 202]:
            result = response.json()
            job_id = result.get('indexing_job', {}).get('id', 'unknown')
            logger.info("Reindex job created: %s", job_id)
            
            duration_ms = (datetime.utcnow() - start_time).total_seconds() * 1000
            
            return {
                "statusCode": 200,
                "body": {
                    "status": "ok",
                    "message": "Reindex job triggered",
                    "job_id": job_id,
                    "kb_id": kb_id,
                    "duration_ms": int(duration_ms)
                }
            }
        else:
            logger.error("API error: %s - %s", response.status_code, response.text)
            return {
                "statusCode": response.status_code,
                "body": {
                    "error": f"API returned {response.status_code}",
                    "details": response.text[:500]
                }
            }
            
    except requests.exceptions.Timeout:
        logger.error("Request timed out")
        return {
            "statusCode": 504,
            "body": {"error": "Request timed out"}
        }
    except Exception as e:
        logger.error("Error triggering reindex: %s", str(e))
        return {
            "statusCode": 500,
            "body": {"error": str(e)}
        }

