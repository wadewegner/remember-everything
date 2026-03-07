#!/usr/bin/env python3
"""
Requeue failed messages back to the pending queue.
Usage: python3 scripts/requeue_failed.py
"""

import os
import sys
import json

try:
    import redis
except ImportError:
    print("Error: Missing redis. Run: pip3 install redis")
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
    
    print("")
    print("═" * 60)
    print("  REQUEUE FAILED MESSAGES")
    print("═" * 60)
    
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
        
        # Get failed count
        failed_count = valkey.llen(failed_list)
        print(f"\n  Found {failed_count} failed messages")
        
        if failed_count == 0:
            print("  Nothing to requeue.")
            return
        
        # Move all failed messages back to pending
        requeued = 0
        while True:
            msg = valkey.rpoplpush(failed_list, queue_list)
            if msg is None:
                break
            
            # Reset attempt count if it's JSON
            try:
                data = json.loads(msg)
                if 'attempt' in data:
                    data['attempt'] = 1
                    # Remove from queue and re-add with reset attempt
                    valkey.lrem(queue_list, 1, msg)
                    valkey.lpush(queue_list, json.dumps(data))
            except:
                pass
            
            requeued += 1
        
        print(f"  \033[92m✓ Requeued {requeued} messages\033[0m")
        
        # Show new counts
        pending = valkey.llen(queue_list)
        failed = valkey.llen(failed_list)
        print(f"\n  Pending queue: {pending}")
        print(f"  Failed queue: {failed}")
        
        valkey.close()
    except Exception as e:
        print(f"  \033[91m✗ Error: {e}\033[0m")
    
    print("")

if __name__ == '__main__':
    main()



