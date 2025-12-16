#!/bin/bash
# Pipeline Status Dashboard
# Shows the state of all components in the Remember Everything system

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo ""
echo "════════════════════════════════════════════════════════════════"
echo "  REMEMBER EVERYTHING - PIPELINE STATUS"
echo "  $(date)"
echo "════════════════════════════════════════════════════════════════"

# 1. macOS App Status
echo ""
echo -e "${BLUE}▶ macOS APP${NC}"
echo "─────────────────────────────────────────"
if pgrep -x "RememberEverything" > /dev/null 2>&1; then
    echo -e "  Status: ${GREEN}RUNNING${NC}"
    PID=$(pgrep -x "RememberEverything")
    echo "  PID: $PID"
else
    echo -e "  Status: ${RED}NOT RUNNING${NC}"
fi

# Check local storage for recent captures
LOCAL_DIR="$HOME/RememberEverything/data"
if [ -d "$LOCAL_DIR" ]; then
    RECENT_LOCAL=$(find "$LOCAL_DIR" -name "*.png" -mmin -5 2>/dev/null | wc -l | tr -d ' ')
    TOTAL_LOCAL=$(find "$LOCAL_DIR" -name "*.png" 2>/dev/null | wc -l | tr -d ' ')
    echo "  Local images (last 5 min): $RECENT_LOCAL"
    echo "  Local images (total): $TOTAL_LOCAL"
    
    # Show most recent capture
    LATEST=$(find "$LOCAL_DIR" -name "*.png" -type f 2>/dev/null | xargs ls -t 2>/dev/null | head -1)
    if [ -n "$LATEST" ]; then
        LATEST_TIME=$(stat -f "%Sm" -t "%Y-%m-%d %H:%M:%S" "$LATEST" 2>/dev/null || echo "unknown")
        LATEST_NAME=$(basename "$LATEST")
        echo "  Latest capture: $LATEST_NAME ($LATEST_TIME)"
    fi
else
    echo -e "  Local storage: ${YELLOW}Not found${NC} ($LOCAL_DIR)"
fi

# 2. Spaces - Raw Bucket (uploads)
echo ""
echo -e "${BLUE}▶ SPACES - RAW BUCKET (uploads)${NC}"
echo "─────────────────────────────────────────"
# Use doctl to list recent uploads
RAW_FILES=$(doctl compute cdn list 2>/dev/null || echo "")

# We need to use s3cmd or similar - let's check via function logs instead
echo "  Checking via recent function activity..."

# 3. Serverless Function Status
echo ""
echo -e "${BLUE}▶ SERVERLESS FUNCTION${NC}"
echo "─────────────────────────────────────────"
ACTIVATIONS=$(doctl serverless activations list --limit 5 --no-header 2>/dev/null)
if [ -n "$ACTIVATIONS" ]; then
    echo "  Recent activations:"
    echo "$ACTIVATIONS" | while read -r line; do
        DATETIME=$(echo "$line" | awk '{print $1, $2}')
        STATUS=$(echo "$line" | awk '{print $3}')
        DURATION=$(echo "$line" | awk '{print $11}')
        
        if [ "$STATUS" = "success" ]; then
            echo -e "    ${GREEN}✓${NC} $DATETIME - ${DURATION}ms"
        else
            echo -e "    ${RED}✗${NC} $DATETIME - $STATUS"
        fi
    done
else
    echo -e "  ${YELLOW}No recent activations${NC}"
fi

# Get latest activation result
echo ""
echo "  Latest result:"
LATEST_ID=$(doctl serverless activations list --limit 1 --no-header 2>/dev/null | awk '{print $5}')
if [ -n "$LATEST_ID" ]; then
    RESULT=$(doctl serverless activations result "$LATEST_ID" 2>/dev/null)
    PROCESSED=$(echo "$RESULT" | jq -r '.body.processed // 0' 2>/dev/null)
    STATUS=$(echo "$RESULT" | jq -r '.body.status // "unknown"' 2>/dev/null)
    echo "    Processed: $PROCESSED images"
    echo "    Status: $STATUS"
    
    # Show individual results
    echo "$RESULT" | jq -r '.body.results[]? | "    → \(.status): \(.image_key // .error)"' 2>/dev/null | head -3
fi

# 4. Queue Status (via function invoke)
echo ""
echo -e "${BLUE}▶ VALKEY QUEUE${NC}"
echo "─────────────────────────────────────────"
echo "  (Queue depth shown in function results above)"
echo "  To check manually: invoke function and look at 'processed' count"

# 5. Summary
echo ""
echo "════════════════════════════════════════════════════════════════"
echo -e "${BLUE}QUICK COMMANDS:${NC}"
echo "  View function logs:  doctl serverless activations logs <ID>"
echo "  Invoke function:     doctl serverless functions invoke process-images/process"
echo "  List activations:    doctl serverless activations list --limit 10"
echo "════════════════════════════════════════════════════════════════"
echo ""

