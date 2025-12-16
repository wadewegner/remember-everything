#!/bin/bash
# Deploy the serverless function to DigitalOcean Functions
#
# Prerequisites:
#   1. Install doctl: brew install doctl
#   2. Authenticate: doctl auth init
#   3. Create namespace: doctl serverless namespaces create --label remember-everything --region nyc3
#   4. Connect to namespace: doctl serverless connect remember-everything

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
SERVERLESS_DIR="$PROJECT_ROOT/serverless"

echo "=== Remember Everything Function Deployment ==="
echo ""

# Check if doctl is installed
if ! command -v doctl &> /dev/null; then
    echo "Error: doctl is not installed. Install it with: brew install doctl"
    exit 1
fi

# Check if connected to a namespace
if ! doctl serverless status &> /dev/null; then
    echo "Error: Not connected to a serverless namespace."
    echo "Run: doctl serverless connect remember-everything"
    exit 1
fi

# Check for .env file
if [ ! -f "$SERVERLESS_DIR/.env" ]; then
    echo "Error: $SERVERLESS_DIR/.env not found"
    echo "Copy .env.example to .env and fill in your credentials"
    exit 1
fi

# Load environment variables
source "$SERVERLESS_DIR/.env"

# Deploy the function
echo "Deploying to DigitalOcean Functions..."
cd "$SERVERLESS_DIR"
doctl serverless deploy . --env ".env"

echo ""
echo "=== Deployment Complete ==="
echo ""
echo "View logs with:"
echo "  doctl serverless functions get process-images/process --logs"
echo ""
echo "Invoke manually with:"
echo "  doctl serverless functions invoke process-images/process"

