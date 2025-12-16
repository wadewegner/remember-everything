#!/usr/bin/env python3
"""
Check DigitalOcean Spaces buckets for recent uploads and processed files.
Usage: python3 check_spaces.py [--raw] [--processed] [--all]
"""

import os
import sys
import json
from datetime import datetime, timezone, timedelta

try:
    import boto3
    from botocore.config import Config
except ImportError:
    print("Error: boto3 not installed. Run: pip3 install boto3")
    sys.exit(1)

# Load config from .env file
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
    raw_bucket = env.get('SPACES_RAW_BUCKET', 'remember-everything-raw')
    processed_bucket = env.get('SPACES_PROCESSED_BUCKET', 'remember-everything-processed')
    
    if not access_key or not secret_key:
        print("Error: SPACES_ACCESS_KEY and SPACES_SECRET_KEY must be set in serverless/.env")
        sys.exit(1)
    
    # Create S3 client for DO Spaces
    s3 = boto3.client(
        's3',
        endpoint_url=endpoint,
        region_name=region,
        aws_access_key_id=access_key,
        aws_secret_access_key=secret_key,
        config=Config(signature_version='s3v4')
    )
    
    now = datetime.now(timezone.utc)
    five_min_ago = now - timedelta(minutes=5)
    one_hour_ago = now - timedelta(hours=1)
    
    print("")
    print("═" * 60)
    print("  DIGITALOCEAN SPACES STATUS")
    print(f"  {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
    print("═" * 60)
    
    # Check RAW bucket
    print("")
    print("\033[94m▶ RAW BUCKET\033[0m (uploads from macOS app)")
    print("─" * 45)
    print(f"  Bucket: {raw_bucket}")
    
    try:
        # Paginate to get all objects
        objects = []
        paginator = s3.get_paginator('list_objects_v2')
        for page in paginator.paginate(Bucket=raw_bucket, Prefix='uploads/'):
            objects.extend(page.get('Contents', []))
        
        # Sort by last modified (newest first)
        objects.sort(key=lambda x: x['LastModified'], reverse=True)
        
        recent_5min = [o for o in objects if o['LastModified'] > five_min_ago]
        recent_1hr = [o for o in objects if o['LastModified'] > one_hour_ago]
        
        print(f"  Total files: {len(objects)}")
        print(f"  Last 5 minutes: {len(recent_5min)}")
        print(f"  Last hour: {len(recent_1hr)}")
        
        if objects:
            print("")
            print("  Most recent uploads:")
            for obj in objects[:5]:
                age = now - obj['LastModified']
                age_str = format_age(age)
                size_kb = obj['Size'] / 1024
                name = obj['Key'].split('/')[-1]
                print(f"    • {name} ({size_kb:.0f}KB) - {age_str} ago")
    except Exception as e:
        print(f"  \033[91mError: {e}\033[0m")
    
    # Check PROCESSED bucket
    print("")
    print("\033[94m▶ PROCESSED BUCKET\033[0m (output from serverless function)")
    print("─" * 45)
    print(f"  Bucket: {processed_bucket}")
    
    try:
        # Paginate to get all objects
        objects = []
        paginator = s3.get_paginator('list_objects_v2')
        for page in paginator.paginate(Bucket=processed_bucket, Prefix='processed/'):
            objects.extend(page.get('Contents', []))
        
        # Sort by last modified (newest first)
        objects.sort(key=lambda x: x['LastModified'], reverse=True)
        
        recent_5min = [o for o in objects if o['LastModified'] > five_min_ago]
        recent_1hr = [o for o in objects if o['LastModified'] > one_hour_ago]
        
        print(f"  Total files: {len(objects)}")
        print(f"  Last 5 minutes: {len(recent_5min)}")
        print(f"  Last hour: {len(recent_1hr)}")
        
        if objects:
            print("")
            print("  Most recent processed:")
            for obj in objects[:5]:
                age = now - obj['LastModified']
                age_str = format_age(age)
                size_kb = obj['Size'] / 1024
                name = obj['Key'].split('/')[-1]
                print(f"    • {name} ({size_kb:.1f}KB) - {age_str} ago")
    except Exception as e:
        print(f"  \033[91mError: {e}\033[0m")
    
    print("")
    print("═" * 60)
    print("")

def format_age(delta):
    """Format a timedelta as a human-readable string."""
    seconds = int(delta.total_seconds())
    if seconds < 60:
        return f"{seconds}s"
    elif seconds < 3600:
        return f"{seconds // 60}m"
    elif seconds < 86400:
        return f"{seconds // 3600}h {(seconds % 3600) // 60}m"
    else:
        return f"{seconds // 86400}d"

if __name__ == '__main__':
    main()

