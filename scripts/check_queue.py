#!/usr/bin/env python3
"""
Check Valkey queue status - shows pending and failed messages.
Usage: python3 check_queue.py
"""

import os
import sys
import json

try:
    import redis
except ImportError:
    print("Error: redis not installed. Run: pip3 install redis")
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
    
    host = env.get('VALKEY_HOST', '')
    port = int(env.get('VALKEY_PORT', '25061'))
    password = env.get('VALKEY_PASSWORD', '')
    use_tls = env.get('VALKEY_TLS', 'true').lower() == 'true'
    queue_list = env.get('VALKEY_QUEUE_LIST', 'images-to-process')
    failed_list = env.get('VALKEY_FAILED_LIST', 'images-failed')
    
    if not host or not password:
        print("Error: VALKEY_HOST and VALKEY_PASSWORD must be set in serverless/.env")
        sys.exit(1)
    
    print("")
    print("═" * 60)
    print("  VALKEY QUEUE STATUS")
    print("═" * 60)
    
    try:
        client = redis.Redis(
            host=host,
            port=port,
            password=password,
            ssl=use_tls,
            ssl_cert_reqs=None,
            decode_responses=True
        )
        
        # Test connection
        client.ping()
        print(f"\n  \033[92m✓ Connected to Valkey\033[0m")
        print(f"  Host: {host}:{port}")
        
        # Get queue lengths
        pending_count = client.llen(queue_list)
        failed_count = client.llen(failed_list)
        
        print("")
        print("\033[94m▶ QUEUE DEPTHS\033[0m")
        print("─" * 45)
        
        if pending_count == 0:
            print(f"  Pending ({queue_list}): \033[92m{pending_count}\033[0m")
        else:
            print(f"  Pending ({queue_list}): \033[93m{pending_count}\033[0m")
        
        if failed_count == 0:
            print(f"  Failed ({failed_list}): \033[92m{failed_count}\033[0m")
        else:
            print(f"  Failed ({failed_list}): \033[91m{failed_count}\033[0m")
        
        # Show pending messages
        if pending_count > 0:
            print("")
            print("\033[94m▶ PENDING MESSAGES\033[0m (next to process)")
            print("─" * 45)
            messages = client.lrange(queue_list, 0, 4)  # Get first 5
            for i, msg in enumerate(messages):
                try:
                    data = json.loads(msg)
                    key = data.get('image_key', 'unknown')
                    attempt = data.get('attempt', 1)
                    print(f"  {i+1}. {key} (attempt {attempt})")
                except:
                    print(f"  {i+1}. {msg[:60]}...")
        
        # Show failed messages
        if failed_count > 0:
            print("")
            print("\033[94m▶ FAILED MESSAGES\033[0m")
            print("─" * 45)
            messages = client.lrange(failed_list, 0, 4)  # Get first 5
            for i, msg in enumerate(messages):
                try:
                    data = json.loads(msg)
                    key = data.get('image_key', 'unknown')
                    error = data.get('error', 'unknown error')[:50]
                    print(f"  {i+1}. {key}")
                    print(f"      Error: {error}")
                except:
                    print(f"  {i+1}. {msg[:60]}...")
        
        client.close()
        
    except redis.ConnectionError as e:
        print(f"\n  \033[91m✗ Connection failed: {e}\033[0m")
        sys.exit(1)
    except Exception as e:
        print(f"\n  \033[91m✗ Error: {e}\033[0m")
        sys.exit(1)
    
    print("")
    print("═" * 60)
    print("")

if __name__ == '__main__':
    main()

