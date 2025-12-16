#!/usr/bin/env python3
"""
View the contents of processed files from the processed bucket.
Usage: 
  python3 view_processed.py          # Show most recent
  python3 view_processed.py --list   # List recent files
  python3 view_processed.py <key>    # Show specific file
"""

import os
import sys

try:
    import boto3
    from botocore.config import Config
except ImportError:
    print("Error: boto3 not installed. Run: pip3 install boto3")
    sys.exit(1)

def load_env():
    env_path = os.path.join(os.path.dirname(__file__), '..', 'serverless', '.env')
    env = {}
    if os.path.exists(env_path):
        with open(env_path) as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith('#') and '=' in line:
                    key, value = line.split('=', 1)
                    env[key] = value.strip('"').strip("'")
    return env

def main():
    env = load_env()
    
    endpoint = env.get('SPACES_ENDPOINT', 'https://sfo3.digitaloceanspaces.com')
    region = env.get('SPACES_REGION', 'sfo3')
    access_key = env.get('SPACES_ACCESS_KEY', '')
    secret_key = env.get('SPACES_SECRET_KEY', '')
    processed_bucket = env.get('SPACES_PROCESSED_BUCKET', 'remember-everything-processed')
    
    if not access_key or not secret_key:
        print("Error: SPACES_ACCESS_KEY and SPACES_SECRET_KEY must be set in serverless/.env")
        sys.exit(1)
    
    s3 = boto3.client(
        's3',
        endpoint_url=endpoint,
        region_name=region,
        aws_access_key_id=access_key,
        aws_secret_access_key=secret_key,
        config=Config(signature_version='s3v4')
    )
    
    # Get all processed files
    objects = []
    paginator = s3.get_paginator('list_objects_v2')
    for page in paginator.paginate(Bucket=processed_bucket, Prefix='processed/'):
        objects.extend(page.get('Contents', []))
    
    if not objects:
        print("No processed files found.")
        sys.exit(0)
    
    # Sort by last modified (newest first)
    objects.sort(key=lambda x: x['LastModified'], reverse=True)
    
    # Handle arguments
    if len(sys.argv) > 1:
        if sys.argv[1] == '--list':
            print("\n  Recent processed files:")
            print("  " + "─" * 50)
            for i, obj in enumerate(objects[:20]):
                name = obj['Key'].split('/')[-1]
                size = obj['Size'] / 1024
                print(f"  {i+1:2}. {name} ({size:.1f}KB)")
            print("")
            return
        else:
            # Specific key requested - find it in the list
            search = sys.argv[1]
            key = None
            for obj in objects:
                if search in obj['Key']:
                    key = obj['Key']
                    break
            if not key:
                print(f"Error: No file matching '{search}' found")
                sys.exit(1)
    else:
        # Default: most recent
        key = objects[0]['Key']
    
    # Fetch and display the file
    try:
        response = s3.get_object(Bucket=processed_bucket, Key=key)
        content = response['Body'].read().decode('utf-8')
        
        print("")
        print("═" * 70)
        print(f"  FILE: {key.split('/')[-1]}")
        print(f"  PATH: {key}")
        print("═" * 70)
        print("")
        print(content)
        print("")
        print("═" * 70)
        print("")
        
    except s3.exceptions.NoSuchKey:
        print(f"Error: File not found: {key}")
        sys.exit(1)
    except Exception as e:
        print(f"Error: {e}")
        sys.exit(1)

if __name__ == '__main__':
    main()

