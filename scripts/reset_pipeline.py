#!/usr/bin/env python3
"""
Reset the entire pipeline - clears Spaces buckets and Valkey queues.
Usage: python3 reset_pipeline.py [--confirm]

WARNING: This will DELETE all data. Use --confirm to actually run.
"""

import os
import sys

try:
    import boto3
    from botocore.config import Config
    import redis
except ImportError:
    print("Error: Missing dependencies. Run: pip3 install boto3 redis")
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

def clear_bucket(s3, bucket_name, prefix=''):
    """Delete all objects in a bucket with optional prefix."""
    deleted = 0
    paginator = s3.get_paginator('list_objects_v2')
    
    for page in paginator.paginate(Bucket=bucket_name, Prefix=prefix):
        objects = page.get('Contents', [])
        if not objects:
            continue
        
        # Delete in batches of 1000
        delete_keys = [{'Key': obj['Key']} for obj in objects]
        s3.delete_objects(Bucket=bucket_name, Delete={'Objects': delete_keys})
        deleted += len(delete_keys)
        print(f"    Deleted {deleted} objects...", end='\r')
    
    return deleted

def main():
    # Check for --confirm flag
    if '--confirm' not in sys.argv:
        print("")
        print("╔══════════════════════════════════════════════════════════════╗")
        print("║  ⚠️  WARNING: PIPELINE RESET                                  ║")
        print("╠══════════════════════════════════════════════════════════════╣")
        print("║  This will PERMANENTLY DELETE:                               ║")
        print("║    • All images in the raw Spaces bucket                     ║")
        print("║    • All processed files in the processed Spaces bucket      ║")
        print("║    • All messages in the Valkey queue                        ║")
        print("║    • All messages in the failed queue                        ║")
        print("╠══════════════════════════════════════════════════════════════╣")
        print("║  Run with --confirm to proceed:                              ║")
        print("║    python3 scripts/reset_pipeline.py --confirm               ║")
        print("╚══════════════════════════════════════════════════════════════╝")
        print("")
        sys.exit(0)
    
    env = load_env()
    
    print("")
    print("═" * 60)
    print("  RESETTING PIPELINE")
    print("═" * 60)
    
    # Initialize S3 client
    s3 = boto3.client(
        's3',
        endpoint_url=env.get('SPACES_ENDPOINT'),
        region_name=env.get('SPACES_REGION'),
        aws_access_key_id=env.get('SPACES_ACCESS_KEY'),
        aws_secret_access_key=env.get('SPACES_SECRET_KEY'),
        config=Config(signature_version='s3v4')
    )
    
    raw_bucket = env.get('SPACES_RAW_BUCKET', 'remember-everything-raw')
    processed_bucket = env.get('SPACES_PROCESSED_BUCKET', 'remember-everything-processed')
    
    # Clear raw bucket
    print("")
    print(f"  \033[94m▶ Clearing raw bucket:\033[0m {raw_bucket}")
    try:
        deleted = clear_bucket(s3, raw_bucket, 'uploads/')
        print(f"    \033[92m✓ Deleted {deleted} objects\033[0m")
    except Exception as e:
        print(f"    \033[91m✗ Error: {e}\033[0m")
    
    # Clear processed bucket
    print("")
    print(f"  \033[94m▶ Clearing processed bucket:\033[0m {processed_bucket}")
    try:
        deleted = clear_bucket(s3, processed_bucket, 'processed/')
        print(f"    \033[92m✓ Deleted {deleted} objects\033[0m")
    except Exception as e:
        print(f"    \033[91m✗ Error: {e}\033[0m")
    
    # Initialize Redis/Valkey client
    print("")
    print("  \033[94m▶ Clearing Valkey queues\033[0m")
    try:
        valkey = redis.Redis(
            host=env.get('VALKEY_HOST'),
            port=int(env.get('VALKEY_PORT', '25061')),
            password=env.get('VALKEY_PASSWORD'),
            ssl=env.get('VALKEY_TLS', 'true').lower() == 'true',
            ssl_cert_reqs=None,
            decode_responses=True
        )
        
        queue_list = env.get('VALKEY_QUEUE_LIST', 'images-to-process')
        failed_list = env.get('VALKEY_FAILED_LIST', 'images-failed')
        
        # Get counts before clearing
        pending_count = valkey.llen(queue_list)
        failed_count = valkey.llen(failed_list)
        
        # Clear queues
        valkey.delete(queue_list)
        valkey.delete(failed_list)
        
        print(f"    \033[92m✓ Cleared {pending_count} pending messages\033[0m")
        print(f"    \033[92m✓ Cleared {failed_count} failed messages\033[0m")
        
        valkey.close()
    except Exception as e:
        print(f"    \033[91m✗ Error: {e}\033[0m")
    
    print("")
    print("═" * 60)
    print("  \033[92m✓ PIPELINE RESET COMPLETE\033[0m")
    print("═" * 60)
    print("")

if __name__ == '__main__':
    main()

