"""
Main entry point for the DO Functions image processing function.
Triggered every 10 seconds via cron, consumes messages from Valkey queue.
"""

import os
import json
import logging
import asyncio
from datetime import datetime

from valkey_client import ValkeyClient
from spaces_client import SpacesClient
from inference_client import InferenceClient
from output_formatter import OutputFormatter

# Configure logging
log_level = os.environ.get('LOG_LEVEL', 'INFO')
logging.basicConfig(level=getattr(logging, log_level))
logger = logging.getLogger(__name__)


def main(args: dict) -> dict:
    """
    Main function entry point called by DO Functions runtime.
    
    Args:
        args: Dictionary of function arguments (unused for scheduled trigger)
    
    Returns:
        Dictionary with status and processing results
    """
    start_time = datetime.utcnow()
    logger.info("Function invoked at %s", start_time.isoformat())
    
    try:
        # Initialize clients
        valkey = ValkeyClient.from_env()
        spaces = SpacesClient.from_env()
        inference = InferenceClient.from_env()
        
        batch_size = int(os.environ.get('BATCH_SIZE', '6'))
        max_retries = int(os.environ.get('MAX_RETRIES', '3'))
        
        # Consume messages from queue
        messages = valkey.consume_batch(batch_size=batch_size, timeout_seconds=5)
        
        if not messages:
            logger.info("No messages in queue")
            return {
                "statusCode": 200,
                "body": {"status": "ok", "processed": 0, "message": "No messages in queue"}
            }
        
        logger.info("Processing %d messages", len(messages))
        
        results = []
        for message in messages:
            try:
                result = process_image(message, spaces, inference, valkey, max_retries)
                results.append(result)
            except Exception as e:
                logger.error("Failed to process message %s: %s", message.get('image_key'), str(e))
                results.append({"image_key": message.get('image_key'), "status": "error", "error": str(e)})
        
        duration_ms = (datetime.utcnow() - start_time).total_seconds() * 1000
        
        return {
            "statusCode": 200,
            "body": {
                "status": "ok",
                "processed": len(results),
                "duration_ms": round(duration_ms),
                "results": results
            }
        }
        
    except Exception as e:
        logger.exception("Function error: %s", str(e))
        return {
            "statusCode": 500,
            "body": {"status": "error", "error": str(e)}
        }


def process_image(message: dict, spaces: SpacesClient, inference: InferenceClient, 
                  valkey: ValkeyClient, max_retries: int) -> dict:
    """
    Process a single image from the queue.
    
    Args:
        message: Queue message containing image_key, timestamp, attempt
        spaces: SpacesClient for fetching/uploading
        inference: InferenceClient for vision model
        valkey: ValkeyClient for requeue on failure
        max_retries: Maximum retry attempts before dead letter
    
    Returns:
        Processing result dictionary
    """
    image_key = message.get('image_key')
    attempt = message.get('attempt', 1)
    timestamp = message.get('timestamp')
    
    logger.info("Processing image: %s (attempt %d)", image_key, attempt)
    
    try:
        # 1. Fetch image from raw bucket
        image_data = spaces.download_image(image_key)
        logger.info("Downloaded %d bytes from %s", len(image_data), image_key)
        
        # 2. Send to inference
        inference_start = datetime.utcnow()
        extraction_result = inference.extract_context(image_data)
        inference_duration_ms = (datetime.utcnow() - inference_start).total_seconds() * 1000
        logger.info("Inference completed in %.0fms", inference_duration_ms)
        
        # 3. Format output
        processed_key = image_key.replace('uploads/', 'processed/').replace('.jpg', '.txt')
        
        # Parse timestamp from filename: uploads/2025/12/16/20251216T143210Z-display-0.jpg
        parts = image_key.split('/')
        filename = parts[-1]  # 20251216T143210Z-display-0.jpg
        name_parts = filename.replace('.jpg', '').split('-')
        file_timestamp = name_parts[0]  # 20251216T143210Z
        display_id = name_parts[-1].replace('display-', '') if 'display-' in filename else '0'
        
        output_content = OutputFormatter.format(
            timestamp_utc=timestamp or file_timestamp,
            display_id=display_id,
            image_file=image_key,
            extraction_result=extraction_result,
            model_name=inference.model_name,
            inference_duration_ms=inference_duration_ms
        )
        
        # 4. Upload to processed bucket
        spaces.upload_processed(processed_key, output_content)
        logger.info("Uploaded processed file: %s", processed_key)
        
        return {
            "image_key": image_key,
            "processed_key": processed_key,
            "status": "success",
            "inference_duration_ms": round(inference_duration_ms)
        }
        
    except Exception as e:
        logger.error("Processing failed for %s: %s", image_key, str(e))
        
        # Retry or move to dead letter
        if attempt < max_retries:
            # Requeue with incremented attempt
            message['attempt'] = attempt + 1
            valkey.requeue(message)
            logger.info("Requeued %s for retry (attempt %d)", image_key, attempt + 1)
        else:
            # Move to dead letter queue
            valkey.dead_letter(message, str(e))
            logger.warning("Moved %s to dead letter queue after %d attempts", image_key, attempt)
        
        return {
            "image_key": image_key,
            "status": "failed",
            "error": str(e),
            "attempt": attempt
        }

