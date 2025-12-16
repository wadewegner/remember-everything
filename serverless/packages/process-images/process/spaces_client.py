"""
DigitalOcean Spaces client for image download and upload.
"""

import os
import logging
import boto3
from botocore.config import Config

logger = logging.getLogger(__name__)


class SpacesClient:
    """Client for interacting with DigitalOcean Spaces (S3-compatible)."""
    
    def __init__(self, endpoint: str, region: str, access_key: str, secret_key: str,
                 raw_bucket: str, processed_bucket: str):
        """
        Initialize Spaces client.
        
        Args:
            endpoint: Spaces endpoint URL
            region: Spaces region (e.g., nyc3)
            access_key: Spaces access key
            secret_key: Spaces secret key
            raw_bucket: Bucket for raw images
            processed_bucket: Bucket for processed output
        """
        self.raw_bucket = raw_bucket
        self.processed_bucket = processed_bucket
        
        # Create boto3 client for S3-compatible API
        self.client = boto3.client(
            's3',
            endpoint_url=endpoint,
            region_name=region,
            aws_access_key_id=access_key,
            aws_secret_access_key=secret_key,
            config=Config(signature_version='s3v4')
        )
        
        logger.info("Initialized Spaces client for %s (raw: %s, processed: %s)",
                    endpoint, raw_bucket, processed_bucket)
    
    @classmethod
    def from_env(cls) -> "SpacesClient":
        """Create client from environment variables."""
        endpoint = os.environ.get('SPACES_ENDPOINT', '')
        region = os.environ.get('SPACES_REGION', 'nyc3')
        access_key = os.environ.get('SPACES_ACCESS_KEY', '')
        secret_key = os.environ.get('SPACES_SECRET_KEY', '')
        raw_bucket = os.environ.get('SPACES_RAW_BUCKET', 'remember-everything-raw')
        processed_bucket = os.environ.get('SPACES_PROCESSED_BUCKET', 'remember-everything-processed')
        
        if not endpoint or not access_key or not secret_key:
            raise ValueError("SPACES_ENDPOINT, SPACES_ACCESS_KEY, and SPACES_SECRET_KEY must be set")
        
        return cls(endpoint, region, access_key, secret_key, raw_bucket, processed_bucket)
    
    def download_image(self, key: str) -> bytes:
        """
        Download an image from the raw bucket.
        
        Args:
            key: Object key in the raw bucket
        
        Returns:
            Image data as bytes
        """
        response = self.client.get_object(Bucket=self.raw_bucket, Key=key)
        return response['Body'].read()
    
    def upload_processed(self, key: str, content: str):
        """
        Upload processed text output to the processed bucket.
        
        Args:
            key: Object key for the processed file
            content: Text content to upload
        """
        self.client.put_object(
            Bucket=self.processed_bucket,
            Key=key,
            Body=content.encode('utf-8'),
            ContentType='text/plain; charset=utf-8'
        )

