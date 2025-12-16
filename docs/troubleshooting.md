# Troubleshooting Guide

## macOS App Issues

### App Doesn't Capture Full Windows

**Symptom:** Screenshots only show desktop wallpaper, not application windows.

**Cause:** Screen Recording permission not granted.

**Fix:**
1. Open System Settings → Privacy & Security → Screen Recording
2. Find RememberEverything and enable it
3. Restart the app

### Uploads Failing

**Symptom:** Log shows "Upload failed" errors.

**Debug:**
```bash
# Check the log file
tail -f /tmp/RememberEverything-debug.log
```

**Common causes:**
- Wrong Spaces credentials in `config.json`
- Network connectivity issues
- Bucket doesn't exist

**Fix:**
1. Verify credentials in `~/Library/Application Support/RememberEverything/config.json`
2. Test credentials with `aws s3 ls s3://your-bucket --endpoint-url https://nyc3.digitaloceanspaces.com`

### Queue Push Failing

**Symptom:** Images upload but "[Valkey] Failed" in logs.

**Common causes:**
- Wrong Valkey credentials
- Firewall blocking port 25061
- Cluster not in "online" state

**Fix:**
1. Check Valkey credentials in config
2. Verify cluster is online in DO Console
3. Test connection:
   ```bash
   redis-cli -h your-cluster.valkey.db.ondigitalocean.com -p 25061 --tls -a your-password PING
   ```

### App Won't Start

**Symptom:** App launches but immediately quits.

**Debug:**
```bash
# Check startup log
cat /tmp/RememberEverything-startup-probe

# Run from terminal to see errors
/path/to/RememberEverything.app/Contents/MacOS/RememberEverything
```

## Serverless Function Issues

### Function Not Processing

**Symptom:** Queue depth keeps growing, no processed files appearing.

**Debug:**
```bash
# Check function logs
doctl serverless functions get process-images/process --logs

# Check queue depth manually
redis-cli -h your-cluster... LLEN images-to-process
```

**Common causes:**
- Function not deployed
- Cron trigger not working
- Environment variables not set

**Fix:**
1. Verify deployment: `doctl serverless functions list`
2. Check environment: `doctl serverless functions config get process-images/process`
3. Redeploy: `./scripts/deploy_function.sh`

### Inference Errors

**Symptom:** Logs show "Inference failed" or timeout errors.

**Common causes:**
- Invalid DO API token
- Model not available
- Rate limiting

**Fix:**
1. Verify API token has correct scopes
2. Check DO Console for model availability
3. Reduce `BATCH_SIZE` to avoid rate limits

### Dead Letter Queue Growing

**Symptom:** `images-failed` list has many messages.

**Debug:**
```bash
# Check what's failing
redis-cli ... LRANGE images-failed 0 10
```

**Fix:**
1. Check inference client errors in logs
2. Verify Spaces credentials for both buckets
3. Re-process failed messages manually if needed

## Knowledge Base Issues

### Files Not Appearing in KB

**Symptom:** Processed files exist but agent doesn't know about them.

**Common causes:**
- KB sync not configured
- Wrong bucket connected
- Sync delay (up to 60 seconds)

**Fix:**
1. Verify KB is connected to `remember-everything-processed` bucket
2. Trigger manual sync in DO Console
3. Check KB status in GenAI Platform

### Poor Search Results

**Symptom:** Agent gives irrelevant answers.

**Possible causes:**
- Low quality extractions
- Too little context in processed files
- Index not updated

**Fix:**
1. Review sample processed files for quality
2. Adjust inference prompt if needed
3. Rebuild KB index if necessary

## Monitoring Commands

```bash
# macOS app log (live)
tail -f /tmp/RememberEverything-debug.log

# Queue depths
redis-cli -h $VALKEY_HOST -p $VALKEY_PORT --tls -a $VALKEY_PASSWORD <<EOF
LLEN images-to-process
LLEN images-failed
EOF

# Recent function invocations
doctl serverless activations list --limit 10

# Function logs
doctl serverless functions get process-images/process --logs

# Spaces usage
doctl spaces list
```

## Getting Help

1. Check logs first (macOS log, function logs)
2. Verify all credentials are correct
3. Test components individually (Spaces, Valkey, Inference)
4. Check DO Console for service status

