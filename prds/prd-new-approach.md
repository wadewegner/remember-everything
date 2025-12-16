## PRD: Remember Everything - Cloud Processing Architecture

### 1. Introduction / Overview

This PRD describes a complete architecture redesign to address the fundamental bottleneck in the current system: local LLM processing via Ollama is too slow and produces poor quality results. The new approach moves all intelligent processing to the cloud, using DigitalOcean infrastructure throughout.

**Current State (What Exists):**
- macOS background app running on fixed interval (10s default)
- Screen capture using ScreenCaptureKit with proper permissions handling
- Native macOS OCR using Vision framework (fast, reliable)
- Local storage of screenshots as PNG and structured `.txt` files
- Ollama integration for context extraction (working but fatally slow/poor quality)
- No cloud upload implemented

**The Problem:**
1. Local LLM processing takes 30-60+ seconds per image
2. With 10-second capture intervals, processing falls hopelessly behind
3. Open-source vision models produce inconsistent, low-quality extractions
4. The architecture cannot scale or improve without replacing local hardware

**Target State (This PRD):**
- macOS app focuses solely on: capture → immediate upload (no local processing)
- All processing happens in the cloud via DO Serverless Inferencing (multimodal model reads text + extracts context)
- Decoupled pipeline allows independent iteration on processing logic
- Near real-time indexing into knowledge base

### 2. Goals

1. **Eliminate Local Processing Bottleneck**: Remove Ollama and OCR entirely; macOS app becomes a lightweight capture-and-upload client
2. **Achieve Real-Time Processing**: Cloud processing should complete within 30 seconds of capture
3. **Improve Extraction Quality**: Use DO Serverless Inferencing with high-quality multimodal models
4. **Enable Continuous Improvement**: Processing logic can be updated without touching the macOS app
5. **Maintain Privacy**: All data stays within user's DigitalOcean account
6. **Keep Local Backup**: Continue storing images locally for resilience and debugging

### 3. Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              macOS App                                       │
│  ┌──────────────┐    ┌─────────────────────────────────────────────────────┐ │
│  │   Capture    │───▶│  Upload to DO Spaces (raw bucket)                   │ │
│  │  (10s loop)  │    │  + Local backup                                     │ │
│  └──────────────┘    └─────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────────┘
                                                          │
                                                          ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                        DigitalOcean Spaces (Raw Bucket)                      │
│                                                                              │
│   uploads/YYYY/MM/DD/YYYYMMDDTHHMMSSZ-display-N.jpg   (image only)          │
└─────────────────────────────────────────────────────────────────────────────┘
                                                          │
                    macOS app also pushes message to queue after upload
                                                          │
                                                          ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                        DO Managed Valkey (Message Queue)                     │
│                                                                              │
│   List: "images-to-process"                                                 │
│   { "image_key": "uploads/2025/12/16/20251216T143210Z-display-0.jpg" }      │
└─────────────────────────────────────────────────────────────────────────────┘
                                                          │
                              Function polls queue every 10 seconds
                                                          │
                                                          ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                   DigitalOcean Functions (Python 3.11)                       │
│                                                                              │
│   BRPOP from Valkey → fetch image from Spaces → call GPT-5 Vision           │
│   → parse structured response → upload .txt to processed bucket             │
└─────────────────────────────────────────────────────────────────────────────┘
                                                          │
                                                          ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                     DigitalOcean Spaces (Processed Bucket)                   │
│                                                                              │
│   processed/YYYY/MM/DD/YYYYMMDDTHHMMSSZ-display-N.txt                       │
└─────────────────────────────────────────────────────────────────────────────┘
                                                          │
                                   Automatic sync to Knowledge Base
                                                          │
                                                          ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                      DO GenAI Platform Knowledge Base                        │
│                                                                              │
│   OpenSearch-backed RAG index, auto-ingests from processed bucket           │
│   Agent configured to query this KB for user questions                      │
└─────────────────────────────────────────────────────────────────────────────┘
```

### 4. DigitalOcean Infrastructure Setup

Before building any code, provision the following DigitalOcean resources. All resources should be created in the **nyc3** region for consistency and low latency.

#### 4.1 Spaces Object Storage (2 Buckets)

| Bucket | Name | Purpose |
|--------|------|---------|
| Raw | `remember-everything-raw` | Stores uploaded screenshots from macOS app |
| Processed | `remember-everything-processed` | Stores structured `.txt` output from function |

**Setup Steps:**
1. Navigate to DO Console → Spaces → Create a Space
2. Create `remember-everything-raw`:
   - Region: NYC3
   - File Listing: Disabled (private)
   - CDN: Disabled
3. Create `remember-everything-processed`:
   - Same settings as above
4. Generate Spaces Access Keys:
   - Navigate to API → Spaces Keys → Generate New Key
   - Name: `remember-everything-app`
   - Save both Access Key and Secret Key securely

**Bucket Structure:**
```
remember-everything-raw/
  uploads/
    2025/
      12/
        16/
          20251216T143210Z-display-0.jpg
          20251216T143220Z-display-0.jpg
          ...

remember-everything-processed/
  processed/
    2025/
      12/
        16/
          20251216T143210Z-display-0.txt
          20251216T143220Z-display-0.txt
          ...
```

#### 4.2 Managed Valkey (Message Queue)

| Setting | Value |
|---------|-------|
| Name | `remember-everything-queue` |
| Plan | Basic (1GB RAM, $15/month) |
| Region | NYC3 |
| Version | Latest stable |

**Setup Steps:**
1. Navigate to DO Console → Databases → Create Database Cluster
2. Select: Valkey (not PostgreSQL/MySQL)
3. Choose Basic plan (1GB is more than sufficient)
4. Region: NYC3
5. Name: `remember-everything-queue`
6. Wait for provisioning (~5 minutes)
7. Note connection details:
   - Host: `remember-everything-queue-do-user-xxxxx-0.valkey.db.ondigitalocean.com`
   - Port: `25061`
   - Password: (shown in console, copy securely)
   - TLS: Required (default)

**Valkey Lists Used:**
| List Name | Purpose |
|-----------|---------|
| `images-to-process` | Queue of images waiting for processing |
| `images-failed` | Dead letter queue for images that failed 3+ times |

#### 4.3 Functions Namespace

| Setting | Value |
|---------|-------|
| Namespace | `remember-everything` |
| Region | NYC3 |

**Setup Steps:**
1. Install `doctl` CLI: `brew install doctl`
2. Authenticate: `doctl auth init`
3. Create namespace: `doctl serverless namespaces create --label remember-everything --region nyc3`
4. Connect to namespace: `doctl serverless connect remember-everything`

#### 4.4 Serverless Inferencing (GPU)

| Setting | Value |
|---------|-------|
| Model | `openai-gpt-5` (configurable) |
| Endpoint | `https://cloud.digitalocean.com/gen-ai` |

**Setup Steps:**
1. Navigate to DO Console → GenAI Platform → Serverless Inferencing
2. Confirm GPT-5 (or your chosen model) is available
3. Note the API endpoint for your region
4. Use your DO API token for authentication (same token as `doctl`)

**Note:** The model is configurable. To use a different multimodal model, update `DO_INFERENCE_MODEL` in your function environment variables.

#### 4.5 GenAI Platform Knowledge Base

| Setting | Value |
|---------|-------|
| Name | `remember-everything-kb` |
| Data Source | Spaces bucket `remember-everything-processed` |

**Setup Steps:**
1. Navigate to DO Console → GenAI Platform → Knowledge Bases
2. Create new Knowledge Base: `remember-everything-kb`
3. Connect to Spaces bucket: `remember-everything-processed`
4. Configure sync: Automatic on file upload
5. Create or connect to an Agent that uses this KB

#### 4.6 API Tokens & Keys Summary

After setup, you should have collected:

| Credential | Source | Used By |
|------------|--------|---------|
| Spaces Access Key | Spaces → API Keys | macOS app, Function |
| Spaces Secret Key | Spaces → API Keys | macOS app, Function |
| Valkey Host | Database → Connection Details | macOS app, Function |
| Valkey Port | Database → Connection Details | macOS app, Function |
| Valkey Password | Database → Connection Details | macOS app, Function |
| DO API Token | API → Personal Access Tokens | Function (for inferencing) |

---

### 5. Configuration & Secrets Management

All configuration and secrets are managed in a structured way across the project. This section defines where each component stores and reads its configuration.

#### 5.1 Configuration Overview

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         Configuration Locations                              │
├─────────────────────────────────────────────────────────────────────────────┤
│                                                                              │
│  macOS App                                                                   │
│  ├── ~/Library/Application Support/RememberEverything/config.json           │
│  │   (user config - gitignored template provided)                           │
│  └── macos/Config/config.example.json                                       │
│      (template with placeholder values - committed to git)                  │
│                                                                              │
│  DO Function                                                                 │
│  ├── .env (local development - gitignored)                                  │
│  ├── serverless/.env.example (template - committed to git)                  │
│  └── DO Functions Environment Variables (production)                        │
│      (set via doctl or DO Console)                                          │
│                                                                              │
│  Shared Secrets (for reference only - stored in 1Password/similar)          │
│  └── docs/secrets-reference.md (describes what secrets exist, not values)   │
│                                                                              │
└─────────────────────────────────────────────────────────────────────────────┘
```

#### 5.2 macOS App Configuration

**File Location:** `~/Library/Application Support/RememberEverything/config.json`

**Template Location:** `macos/Config/config.example.json` (committed to git)

**Full Schema:**

```json
{
  "version": "3.0",
  
  "capture": {
    "intervalSeconds": 10,
    "imageQuality": 0.8,
    "imageFormat": "jpeg"
  },
  
  "storage": {
    "localDataDirectory": "~/RememberEverything/data",
    "keepLocalDays": 7
  },
  
  "spaces": {
    "endpoint": "https://nyc3.digitaloceanspaces.com",
    "region": "nyc3",
    "bucket": "remember-everything-raw",
    "accessKeyId": "YOUR_SPACES_ACCESS_KEY",
    "secretAccessKey": "YOUR_SPACES_SECRET_KEY"
  },
  
  "valkey": {
    "host": "your-cluster.valkey.db.ondigitalocean.com",
    "port": 25061,
    "password": "YOUR_VALKEY_PASSWORD",
    "tls": true,
    "listName": "images-to-process"
  },
  
  "upload": {
    "enabled": true,
    "retryInitialDelaySeconds": 2,
    "retryMaxDelaySeconds": 60,
    "retryMaxAttempts": 5
  },
  
  "logging": {
    "level": "info",
    "fileEnabled": true
  }
}
```

**First-Time Setup:**
```bash
mkdir -p ~/Library/Application\ Support/RememberEverything
cp macos/Config/config.example.json ~/Library/Application\ Support/RememberEverything/config.json
# Edit config.json with your actual credentials
```

#### 5.3 DO Function Configuration

**Local Development:** `serverless/.env` (gitignored)

**Template:** `serverless/.env.example` (committed to git)

**Full Schema:**

```bash
# DigitalOcean Spaces
SPACES_ENDPOINT=https://nyc3.digitaloceanspaces.com
SPACES_REGION=nyc3
SPACES_RAW_BUCKET=remember-everything-raw
SPACES_PROCESSED_BUCKET=remember-everything-processed
SPACES_ACCESS_KEY=YOUR_SPACES_ACCESS_KEY
SPACES_SECRET_KEY=YOUR_SPACES_SECRET_KEY

# Valkey Message Queue
VALKEY_HOST=your-cluster.valkey.db.ondigitalocean.com
VALKEY_PORT=25061
VALKEY_PASSWORD=YOUR_VALKEY_PASSWORD
VALKEY_TLS=true
VALKEY_QUEUE_LIST=images-to-process
VALKEY_FAILED_LIST=images-failed

# DO Serverless Inferencing
DO_API_TOKEN=YOUR_DO_API_TOKEN
DO_INFERENCE_ENDPOINT=https://cloud.digitalocean.com/gen-ai/inference
DO_INFERENCE_MODEL=openai-gpt-5
DO_INFERENCE_TIMEOUT_SECONDS=30

# Alternative models (uncomment to use):
# DO_INFERENCE_MODEL=meta-llama/Llama-3.2-11B-Vision-Instruct
# DO_INFERENCE_MODEL=anthropic-claude-3.5-sonnet

# Processing Settings
MAX_RETRIES=3
BATCH_SIZE=6
LOG_LEVEL=INFO
```

**Production Deployment:**
```bash
# Set environment variables for the function
doctl serverless functions config set \
  --namespace remember-everything \
  --function process-images/process \
  SPACES_ENDPOINT=https://nyc3.digitaloceanspaces.com \
  SPACES_REGION=nyc3 \
  SPACES_RAW_BUCKET=remember-everything-raw \
  # ... (all variables)
```

#### 5.4 Secrets Reference Document

**File:** `docs/secrets-reference.md` (committed to git, contains NO actual values)

```markdown
# Secrets Reference

This document describes all secrets used by the Remember Everything system.
Actual values should be stored in a secure password manager (e.g., 1Password).

## DigitalOcean Spaces
- **Access Key ID**: 24-character alphanumeric string starting with "DO"
- **Secret Access Key**: 43-character string
- **Where to get**: DO Console → API → Spaces Keys

## Valkey Database
- **Host**: Your Valkey cluster hostname (ends in .valkey.db.ondigitalocean.com)
- **Port**: 25061 (default for managed Valkey)
- **Password**: Auto-generated, shown in DO Console → Databases → your cluster
- **Where to get**: DO Console → Databases → Connection Details

## DO API Token
- **Token**: Personal access token for DO API
- **Scopes needed**: read, write (for GenAI Platform)
- **Where to get**: DO Console → API → Personal Access Tokens
```

#### 5.5 Files That Must NEVER Be Committed

Add to `.gitignore`:
```gitignore
# User configuration with secrets
config.json
.env

# Local pending uploads (contains file paths)
.pending-uploads.json

# macOS app data
~/RememberEverything/

# IDE and system files
.DS_Store
*.xcuserstate
```

---

### 6. Project Structure

The repository contains multiple applications that work together. Here's the complete project layout:

```
remember-everything-ai/
│
├── README.md                           # Project overview and quick start
├── .gitignore                          # Git ignore rules
│
├── docs/                               # Documentation
│   ├── architecture.md                 # Detailed architecture explanation
│   ├── secrets-reference.md            # Describes all required secrets (no values)
│   └── troubleshooting.md              # Common issues and solutions
│
├── prds/                               # Product Requirements Documents
│   ├── prd-remember-everything.md      # Original v1 PRD (historical)
│   ├── prd-remember-everything-v2-serverless.md  # v2 draft (historical)
│   └── prd-new-approach.md             # Current PRD (this document)
│
├── macos/                              # macOS Application
│   ├── project.yml                     # XcodeGen project definition
│   ├── Info.plist                      # App metadata
│   ├── main.swift                      # App entry point
│   ├── AppDelegate.swift               # Main app logic
│   │
│   ├── Config/                         # Configuration
│   │   ├── Config.swift                # Config loader and structs
│   │   └── config.example.json         # Template config (committed)
│   │
│   ├── Capture/                        # Screen capture
│   │   ├── DisplayEnumerator.swift     # Find active displays
│   │   └── ScreenCaptureService.swift  # Capture screenshots
│   │
│   ├── Scheduling/                     # Timer management
│   │   └── CaptureScheduler.swift      # Fixed-interval scheduler
│   │
│   ├── Storage/                        # Local file storage
│   │   └── LocalStorage.swift          # Save images locally
│   │
│   ├── Upload/                         # Cloud upload (NEW)
│   │   ├── SpacesUploadService.swift   # Upload to DO Spaces
│   │   ├── SpacesSigner.swift          # AWS Sig V4 implementation
│   │   ├── ValkeyService.swift         # Push to Valkey queue
│   │   └── UploadQueue.swift           # Local pending queue management
│   │
│   ├── Observability/                  # Logging
│   │   ├── Logger.swift                # OSLog categories
│   │   └── FileLogger.swift            # File-based logging
│   │
│   └── RememberEverything.xcodeproj/   # Generated Xcode project
│
├── serverless/                         # DO Functions (NEW)
│   ├── project.yml                     # DO Functions project config
│   ├── .env.example                    # Environment template (committed)
│   │
│   └── packages/
│       └── process-images/
│           ├── process/                # Main function package
│           │   ├── __main__.py         # Function entry point
│           │   ├── spaces_client.py    # Spaces download/upload
│           │   ├── valkey_client.py    # Queue consumer
│           │   ├── inference_client.py # DO Serverless Inferencing
│           │   └── output_formatter.py # Format .txt output
│           │
│           ├── requirements.txt        # Python dependencies
│           └── build.sh                # Optional build script
│
├── scripts/                            # Utility scripts
│   ├── install_launch_agent.sh         # macOS: install auto-start
│   ├── uninstall_launch_agent.sh       # macOS: remove auto-start
│   ├── deploy_function.sh              # Deploy serverless function
│   └── setup_infrastructure.sh         # Provision DO resources (optional)
│
├── tasks/                              # Task tracking
│   └── tasks-prd-new-approach.md       # Implementation tasks (generated)
│
└── build_macos.sh                      # Build macOS app script
```

#### 6.1 Application Boundaries

| Application | Location | Language | Deploys To |
|-------------|----------|----------|------------|
| macOS Capture App | `macos/` | Swift | Local machine |
| Image Processor | `serverless/packages/process-images/` | Python 3.11 | DO Functions |

#### 6.2 macOS App Build Output

```
.derived/                               # XcodeGen build output (gitignored)
└── macos/
    └── Build/
        └── Products/
            ├── Debug/
            │   └── RememberEverything.app
            └── Release/
                └── RememberEverything.app

/Applications/
└── RememberEverything.app              # Installed app location
```

#### 6.3 User Data Locations (macOS)

```
~/Library/Application Support/RememberEverything/
├── config.json                         # User configuration
└── logs/
    └── debug.log                       # Application logs

~/RememberEverything/
└── data/
    ├── 20251216-143210-main.jpg        # Local image backups
    ├── 20251216-143220-main.jpg
    └── .pending-uploads.json           # Upload queue state

/tmp/
└── RememberEverything-debug.log        # Easy-access log mirror
```

#### 6.4 Serverless Function Structure

```
serverless/
├── project.yml                         # DO Functions project definition
│
└── packages/
    └── process-images/                 # Package name
        ├── process/                    # Function name
        │   ├── __main__.py            # Entry point (required name)
        │   └── *.py                   # Supporting modules
        └── requirements.txt           # Dependencies
```

**project.yml:**
```yaml
targetNamespace: remember-everything
packages:
  - name: process-images
    functions:
      - name: process
        runtime: python:3.11
        main: process/__main__.py
        timeout: 60000
        memory: 512
        triggers:
          - name: every-10-seconds
            type: scheduler
            cron: "*/10 * * * * *"
        environment:
          SPACES_ENDPOINT: ${SPACES_ENDPOINT}
          SPACES_REGION: ${SPACES_REGION}
          SPACES_RAW_BUCKET: ${SPACES_RAW_BUCKET}
          SPACES_PROCESSED_BUCKET: ${SPACES_PROCESSED_BUCKET}
          # ... other env vars reference
```

---

### 7. User Stories

- As a macOS user, I want the app to capture and upload my screen data quickly without slowing down my machine
- As a user, I want high-quality context extraction that correctly identifies applications, window titles, and relevant content
- As a user, I want to query my agent about past activities and get accurate, contextual answers
- As the developer, I want to iterate on extraction prompts and models without rebuilding the macOS app
- As a user, I want raw captures stored so I can reprocess with improved models later

### 8. Functional Requirements

#### 5.1 macOS App Changes

The macOS app becomes radically simpler: capture images and upload them. All processing happens in the cloud.

**Remove:**
- `macos/Extraction/LlmExtractionService.swift` (Ollama integration)
- `macos/Extraction/OCRService.swift` (OCR moves to cloud)
- `macos/Output/TextFormatter.swift` (text formatting moves to cloud)
- All Ollama configuration from `Config.swift` and `config.example.json`
- LLM and OCR processing logic from `AppDelegate.swift`

**Keep (Unchanged):**
- Screen capture via ScreenCaptureKit (`ScreenCaptureService.swift`)
- Display enumeration (`DisplayEnumerator.swift`)
- Scheduling and permission handling
- Local file logging

**Modify:**
- `AppDelegate.swift`: Remove all processing; just capture → upload
- `Config.swift`: Remove ollama config; add spaces config
- `LocalStorage.swift`: Continue storing images locally as backup

**Add:**
- `macos/Upload/SpacesUploadService.swift`: Upload to DigitalOcean Spaces
- `macos/Upload/UploadQueue.swift`: Local queue for retry and offline resilience
- `macos/Upload/ValkeyService.swift`: Push messages to DO Managed Valkey after successful upload

#### 5.2 Upload Format

For each screenshot, upload **one file** to the raw bucket:

**Image File:** `uploads/YYYY/MM/DD/YYYYMMDDTHHMMSSZ-display-N.jpg`
- JPEG format, 80% quality (balances size and quality)
- Original resolution preserved
- Filename encodes timestamp and display identifier

The filename itself contains all the metadata needed:
- `YYYYMMDDTHHMMSSZ`: UTC timestamp of capture
- `display-N`: Which display was captured (0 = main)

No separate metadata file is needed. The cloud function will:
1. Parse the filename for timestamp/display info
2. Send image to DO Serverless Inferencing (multimodal model reads text + extracts context in one call)
3. Produce the structured output

#### 5.3 Upload Service Requirements

- Use DigitalOcean Spaces API (S3-compatible protocol)
- Upload immediately after capture completes
- After successful upload, push message to queue with the image key
- Retry uploads with exponential backoff: initial 2s, max 60s, max 5 attempts
- On permanent failure (4xx), log error and continue (don't block capture loop)
- Maintain local pending queue (simple JSON file) to survive app restarts
- Log upload events: timestamp, file path, size, duration, success/failure, retry count
- Log queue push events: timestamp, image key, success/failure

#### 5.4 Local Storage Changes

- Continue storing images locally (`~/RememberEverything/data/`) as backup
- Remove local `.txt` file generation (text output moves to cloud)
- Add upload status tracking (which files have been successfully uploaded)

#### 5.5 Cloud Processing Service (DigitalOcean Functions)

**Trigger: DO Managed Valkey Queue**

After uploading an image, the macOS app pushes a message to a Valkey list. The function polls the list for new messages.

**Queue Technology:** DigitalOcean Managed Valkey
- Valkey is an open-source Redis-compatible key-value store
- Use `LPUSH` to add messages, `BRPOP` to consume (blocking pop)
- List name: `images-to-process`
- Dead letter list: `images-failed` (for messages that fail processing 3 times)

**Queue Message Format:**
```json
{
  "image_key": "uploads/2025/12/16/20251216T143210Z-display-0.jpg",
  "timestamp": "2025-12-16T14:32:10.123Z",
  "attempt": 1
}
```

**Function Trigger Mechanism:**
Since DO Functions doesn't natively trigger from Valkey, use a scheduled function that:
1. Runs every 10 seconds via DO Functions cron trigger
2. Uses `BRPOP` with 5-second timeout to consume up to 6 messages per invocation
3. Processes messages in parallel within the function

**Processing Steps:**

1. `BRPOP` message from `images-to-process` list
2. Fetch the image from the raw bucket using the `image_key`
3. Send image (base64 encoded) to DO Serverless Inferencing with structured prompt
4. Parse the model response and validate format
5. Format into final structured `.txt` output
6. Upload `.txt` to processed bucket
7. On failure: increment `attempt`, if < 3 re-push to queue, else push to `images-failed`

**Prompt (for DO Serverless Inferencing):**

```
You are analyzing a screenshot from a macOS desktop. Your job is to:
1. Read and extract all visible text from the image
2. Identify what application and activity the user is engaged in
3. Return structured metadata

Return this exact format:

APPLICATION: [The primary application visible - e.g., "Google Chrome", "Slack", "VS Code"]
WINDOW_TITLE: [The title of the active window, if visible]
URL: [Any URL visible in browser address bar or links, or "none"]
ACTIVITY: [Brief description of what the user appears to be doing, 1-2 sentences]
CONTEXT_TYPE: [One of: browser, messaging, document, code, email, terminal, system, other]
KEY_ENTITIES: [Comma-separated list of notable names, companies, or topics mentioned]
EXTRACTED_TEXT: [All readable text from the screenshot, preserving structure where possible]

Be concise and accurate. If something is not clearly visible, mark it as "unknown" rather than guessing.
```

**Processed Output Schema (`.txt`):**

```
=== meta ===
timestamp_utc: 2025-12-16T14:32:10.123Z
display_id: 0
image_file: uploads/2025/12/16/20251216T143210Z-display-0.jpg

=== source ===
app_name: Google Chrome
window_title: Remember Everything PRD - Google Docs
url: https://docs.google.com/document/d/1abc123...
context_type: document

=== activity ===
User is editing a product requirements document titled "Remember Everything PRD" in Google Docs.

=== entities ===
key_entities: Google Docs, Remember Everything

=== text ===
[Full text extracted by the multimodal model from the screenshot]

=== processing ===
model_name: [DO Serverless Inferencing model name]
inference_duration_ms: 2800
processed_at: 2025-12-16T14:32:45.678Z
```

#### 5.6 Knowledge Base Integration

- The processed bucket is configured as source for DO GenAI Platform Knowledge Base
- KB automatically ingests new `.txt` files as they appear
- Knowledge Base uses OpenSearch under the hood for vector/semantic search
- Agent is configured to use this KB for retrieval-augmented generation
- User can query the agent naturally: "What was that Slack conversation about the partner?"

### 9. Non-Goals (Out of Scope)

- **Query UX**: Building a CLI or menubar to search the KB (use existing DO GenAI Platform agent interface)
- **Security/Encryption**: Encryption at rest beyond what DO Spaces provides by default
- **Redaction**: Automatic redaction of sensitive content
- **Multi-user**: This remains a single-user personal tool
- **Real-time Streaming**: Sub-second latency is not required; 30-60 second end-to-end is acceptable
- **Windows/Linux Support**: macOS only for the capture client

### 10. Technical Considerations

#### 7.1 macOS App Stack

- Swift 5.9+
- macOS 14+ (Sonoma) for latest ScreenCaptureKit features
- XcodeGen for project management
- OSLog for structured logging
- URLSession with DO Spaces REST API for uploads (no external SDK needed)

#### 7.2 Upload Implementation

**Decision: Pure URLSession with AWS Signature V4**
- Use URLSession with manual signature generation
- No external dependencies - keep macOS app lightweight
- Swift implementation of AWS Signature V4 algorithm (~100 lines)
- Reference: AWS Signature Version 4 signing process documentation

#### 7.3 DigitalOcean Functions

**Runtime:** Python 3.11
- Better ecosystem for AI/ML work
- Native async support for concurrent processing
- `redis-py` library for Valkey connectivity

**Configuration:**
- Trigger: Scheduled (cron) - `*/10 * * * * *` (every 10 seconds)
- Memory: 512MB
- Timeout: 60 seconds
- Processes up to 6 images per invocation (parallel)

**Dependencies (`requirements.txt`):**
```
redis>=5.0.0
boto3>=1.34.0
requests>=2.31.0
```

#### 7.4 DigitalOcean Serverless Inferencing

**Default Model:** GPT-5 (`openai-gpt-5`)
- Multimodal: understands both images and text
- Can extract text from screenshots without separate OCR
- Excellent at structured output following instructions

**Model is Configurable:** Change `DO_INFERENCE_MODEL` environment variable to use alternatives:
- `openai-gpt-5` (default) - Best quality, higher cost
- `meta-llama/Llama-3.2-11B-Vision-Instruct` - Good quality, lower cost
- `anthropic-claude-3.5-sonnet` - Alternative high-quality option

**API Integration:**
- Endpoint: DO Serverless Inferencing API (region-specific)
- Authentication: Bearer token (DO API key)
- Request: POST with base64-encoded image + text prompt
- Response: Structured text following the prompt format
- Timeout: 30 seconds per request
- Max image size: 4MB (resize if needed)

#### 7.5 Configuration Files

**macOS App (`config.json`):**

```json
{
  "captureIntervalSeconds": 10,
  "dataDirectory": "~/RememberEverything/data",
  "upload": {
    "enabled": true,
    "retryInitialDelaySeconds": 2,
    "retryMaxDelaySeconds": 60,
    "retryMaxAttempts": 5
  },
  "spaces": {
    "endpoint": "https://nyc3.digitaloceanspaces.com",
    "region": "nyc3",
    "bucket": "remember-everything-raw",
    "accessKeyId": "DO00000000000000000000",
    "secretAccessKey": "your-spaces-secret-key"
  },
  "valkey": {
    "host": "your-valkey-cluster.valkey.nyc3.digitalocean.com",
    "port": 25061,
    "password": "your-valkey-password",
    "tls": true,
    "listName": "images-to-process"
  }
}
```

**Cloud Function Environment Variables:**

```bash
# DigitalOcean Spaces (raw bucket)
SPACES_ENDPOINT=https://nyc3.digitaloceanspaces.com
SPACES_REGION=nyc3
SPACES_RAW_BUCKET=remember-everything-raw
SPACES_PROCESSED_BUCKET=remember-everything-processed
SPACES_ACCESS_KEY=DO00000000000000000000
SPACES_SECRET_KEY=your-spaces-secret-key

# DO Managed Valkey
VALKEY_HOST=your-valkey-cluster.valkey.nyc3.digitalocean.com
VALKEY_PORT=25061
VALKEY_PASSWORD=your-valkey-password
VALKEY_TLS=true
VALKEY_QUEUE_LIST=images-to-process
VALKEY_FAILED_LIST=images-failed

# DO Serverless Inferencing
DO_API_TOKEN=your-do-api-token
DO_INFERENCE_ENDPOINT=https://inference.nyc.digitalocean.com/v1/chat/completions
DO_INFERENCE_MODEL=openai-gpt-5
```

**Local Pending Queue File (`~/RememberEverything/data/.pending-uploads.json`):**

```json
{
  "version": 1,
  "pending": [
    {
      "localPath": "/Users/user/RememberEverything/data/20251216-143210-main.jpg",
      "spacesKey": "uploads/2025/12/16/20251216T143210Z-display-0.jpg",
      "capturedAt": "2025-12-16T14:32:10.123Z",
      "attempts": 2,
      "lastAttempt": "2025-12-16T14:32:15.456Z",
      "lastError": "Network timeout"
    }
  ]
}
```

### 11. Implementation Plan

#### Phase 1: Simplify macOS App (1-2 days)

1. Remove `LlmExtractionService.swift` entirely
2. Remove `OCRService.swift` entirely
3. Remove `TextFormatter.swift` entirely
4. Remove Ollama configuration from `Config.swift`
5. Update `AppDelegate.swift` to:
   - Run capture only
   - Save image locally
   - (Upload comes in Phase 2)
6. Update README

**Deliverable:** macOS app that captures and saves images locally only (no processing)

#### Phase 2: Add Upload + Queue Capability (3-4 days)

1. Implement `SpacesUploadService.swift`:
   - AWS Signature V4 implementation in Swift
   - Upload JPEG files to `remember-everything-raw` bucket
   - Date-partitioned keys: `uploads/YYYY/MM/DD/...`
   - Handle errors with exponential backoff
2. Implement `ValkeyService.swift`:
   - TLS connection to DO Managed Valkey
   - `LPUSH` messages to `images-to-process` list
   - Use `redis` Swift package or raw socket with RESP protocol
3. Implement `UploadQueue.swift`:
   - Track pending uploads in `.pending-uploads.json`
   - Process queue on app startup
   - Retry failed uploads periodically
4. Update `AppDelegate.swift`: capture → save locally → upload → push to Valkey
5. Add structured logging for upload and queue operations
6. Test with real DO Spaces bucket and Valkey instance

**Deliverable:** macOS app uploads to DO Spaces and pushes to Valkey within 3 seconds of capture

#### Phase 3: Build Cloud Processing (3-4 days)

1. Provision DO Managed Valkey instance (Basic 1GB tier, nyc3 region)
2. Create `serverless/` folder with DO Functions project structure
3. Implement Python function (`packages/process-images/process/__main__.py`):
   - Cron trigger: every 10 seconds
   - `BRPOP` from `images-to-process` with 5s timeout
   - Fetch image from Spaces using boto3
   - Base64 encode and send to DO Serverless Inferencing
   - Parse structured response
   - Upload `.txt` to `remember-everything-processed` bucket
   - Error handling: retry 3x then move to `images-failed` list
4. Deploy using `doctl serverless deploy`
5. Test end-to-end with real captures

**Deliverable:** Queue messages processed within 30 seconds; structured output in processed bucket

#### Phase 4: Knowledge Base Integration (1-2 days)

1. Create/configure processed bucket in DO Spaces
2. Set up DO GenAI Platform Knowledge Base pointing to processed bucket
3. Verify KB ingests new files
4. Configure or update agent to use the KB
5. Test natural language queries

**Deliverable:** End-to-end pipeline working; can query agent about past activities

#### Phase 5: Polish and Documentation (1-2 days)

1. Update README with new architecture
2. Add troubleshooting guide
3. Document KB/agent setup steps
4. Add monitoring/alerting recommendations
5. Create sample queries for the agent

**Deliverable:** Complete, documented system

### 12. Acceptance Criteria

#### macOS App

1. Captures screens every 10 seconds (configurable)
2. Saves JPEG (80% quality) locally to `~/RememberEverything/data/`
3. Uploads image to `remember-everything-raw` bucket within 3 seconds
4. Pushes message to Valkey `images-to-process` list within 1 second of upload
5. Retries failed uploads with exponential backoff (persisted in `.pending-uploads.json`)
6. Continues capturing even if uploads/queue fail
7. No Ollama, OCR, or text processing dependencies remain
8. CPU usage < 5% average; memory < 100MB

#### Cloud Processing

1. Function runs every 10 seconds via cron trigger
2. Consumes messages from Valkey using `BRPOP`
3. GPT-5 Vision inference completes within 30 seconds per image
4. Structured `.txt` output uploaded to `remember-everything-processed` bucket
5. Failed messages (3+ attempts) moved to `images-failed` list
6. Function logs include: image_key, inference_duration, success/failure

#### Knowledge Base

1. New processed files indexed within 60 seconds
2. Agent can answer questions about recent captures
3. Search returns relevant context from past activities

#### End-to-End

1. Capture → searchable in KB: < 2 minutes (p95)
2. Upload success rate: ≥ 99% over 24 hours (with retries)
3. Processing success rate: ≥ 95% over 24 hours

### 13. Success Metrics

| Metric | Target | Measurement |
|--------|--------|-------------|
| macOS app capture + upload + queue | < 3 seconds (p95) | Local logs |
| Upload success rate | > 99% | Cloud metrics |
| Queue-to-processed latency | < 30 seconds (p95) | Function logs |
| End-to-end latency (capture to KB) | < 2 minutes (p95) | Combined |
| Extraction quality (subjective) | App name correct > 90% | Manual review |
| Cost per capture | < $0.01 | DO billing |

### 14. Cost Estimation

**DigitalOcean Spaces (2 buckets):**
- Storage: $5/month for 250GB (shared across both buckets)
- Transfer: First 1TB/month free
- Estimate: **$5/month**

**DigitalOcean Managed Valkey:**
- Basic tier (1GB RAM): $15/month
- More than enough for message queue workload
- Estimate: **$15/month**

**DigitalOcean Functions:**
- Free tier: 25,000 GB-seconds/month
- ~8,640 captures/day = ~259,000/month
- Each invocation: ~512MB × 10s = 5GB-seconds
- ~1.3M GB-seconds/month needed
- Beyond free tier: ~$0.0000185/GB-second
- Estimate: **$20-25/month**

**DigitalOcean Serverless Inferencing:**
- GPT-5 Vision: ~$0.005 per 1K tokens (estimated, higher quality model)
- ~500 tokens per image (input + output)
- ~259,000 images × 0.5K tokens × $0.005 = ~$650/month at full rate
- With 30s capture interval instead of 10s: **$200-250/month**
- *Note: Switch to Llama 3.2 Vision (~$0.001/1K) to reduce to ~$50-100/month*

**Total Estimated Cost (GPT-5, 30s interval): $240-300/month**

*Note: Costs can be significantly reduced by:*
- *Using Llama 3.2 Vision instead of GPT-5: reduces to ~$90-145/month*
- *Increasing capture interval (30s → 60s = 2x cost reduction)*
- *Deleting old raw images after processing*
- *The model is configurable - switch anytime via environment variable*

### 15. Decisions Made

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Message Queue | DO Managed Valkey | Redis-compatible, managed, cost-effective |
| Valkey Tier | Basic 1GB | More than enough for queue workload |
| Spaces Region | nyc3 | Low latency, good availability |
| Raw Bucket Name | `remember-everything-raw` | Clear naming |
| Processed Bucket Name | `remember-everything-processed` | Clear naming |
| Function Runtime | Python 3.11 | Best AI/ML ecosystem |
| Function Trigger | Cron (every 10s) | Simple, reliable |
| Vision Model | GPT-5 (`openai-gpt-5`) | Best quality; configurable via env var |
| Image Format | JPEG 80% quality | Good balance of size/quality |
| Dead Letter Queue | `images-failed` list | Track failed processing |
| Max Retries | 3 attempts | Before moving to dead letter |

### 16. Open Questions

1. **Valkey Connection from Swift**: Use a Swift Redis library or raw RESP protocol implementation?
2. **Bucket Lifecycle**: Auto-delete raw images after 30 days? Keep processed `.txt` forever?
3. **DO Serverless Inferencing Availability**: Confirm GPT-5 is available in nyc3 region
4. **Rate Limits**: What are DO Serverless Inferencing rate limits? May need request throttling
5. **Monitoring**: Use DO Monitoring dashboards or integrate with external tool?

### 17. Risks and Mitigations

| Risk | Impact | Mitigation |
|------|--------|------------|
| DO Serverless Inferencing unavailable | Processing stops | Messages stay in Valkey queue; auto-retry on recovery |
| Network outage (macOS) | Uploads fail | Local `.pending-uploads.json` persists; retry on connectivity |
| Valkey unavailable | Queue push fails | Retry with backoff; images already in Spaces for manual recovery |
| High costs | Unexpected bills | Set DO billing alerts at $100, $150; monitor usage weekly |
| Poor extraction quality | Low KB value | Iterate on prompts; evaluate alternative models |
| Function timeout | Image not processed | Message stays in queue; next invocation picks it up |

### 18. Dependencies & Setup Checklist

**DigitalOcean Resources to Create:**
- [ ] DO Spaces bucket: `remember-everything-raw` (nyc3)
- [ ] DO Spaces bucket: `remember-everything-processed` (nyc3)
- [ ] DO Managed Valkey: Basic 1GB tier (nyc3)
- [ ] DO Functions namespace
- [ ] DO GenAI Platform Knowledge Base (connected to processed bucket)
- [ ] DO API token with appropriate scopes

**Credentials Needed:**
- [ ] Spaces access key and secret
- [ ] Valkey connection string (host, port, password)
- [ ] DO API token for Serverless Inferencing

### 19. Monitoring & Observability

**macOS App Logging:**
- Log file: `~/Library/Application Support/RememberEverything/logs/debug.log`
- Also mirrors to `/tmp/RememberEverything-debug.log` for easy tailing
- Log format: `YYYY-MM-DDTHH:MM:SS.sssZ [Category] Message`
- Categories: `[Capture]`, `[Upload]`, `[Valkey]`, `[Queue]`, `[Error]`

**Function Logging:**
- Use DO Functions built-in logging (viewable in DO console)
- Log each image processed with: timestamp, image_key, inference_ms, success/failure
- Log queue depth periodically for monitoring backlog

**Metrics to Track:**
| Metric | Source | Alert Threshold |
|--------|--------|-----------------|
| Upload success rate | macOS logs | < 95% over 1 hour |
| Queue depth | Valkey `LLEN` | > 100 messages |
| Failed queue depth | Valkey `LLEN images-failed` | > 10 messages |
| Inference latency p95 | Function logs | > 45 seconds |
| Function errors | DO console | > 5% error rate |

**DO Console Dashboards:**
- Functions: Invocations, duration, errors
- Valkey: Memory usage, connections, commands/sec
- Spaces: Storage used, requests, bandwidth

### 20. Appendix: Files to Create/Modify

```
macos/
  AppDelegate.swift              # Simplify: remove all processing, add upload + Valkey push
  
  Config/
    Config.swift                 # Remove ollama, add spaces + valkey config structs
    config.example.json          # Update schema (spaces, valkey, upload settings)
  
  Extraction/                    # DELETE ENTIRE FOLDER
    LlmExtractionService.swift   # DELETE
    OCRService.swift             # DELETE
  
  Output/                        # DELETE ENTIRE FOLDER
    TextFormatter.swift          # DELETE
  
  Storage/
    LocalStorage.swift           # Keep for local image backup
  
  Upload/                        # NEW FOLDER
    SpacesUploadService.swift    # NEW - DO Spaces uploads with AWS Sig V4
    SpacesSigner.swift           # NEW - AWS Signature V4 implementation
    ValkeyService.swift          # NEW - push messages to DO Managed Valkey
    UploadQueue.swift            # NEW - local .pending-uploads.json management

serverless/                      # NEW FOLDER
  project.yml                    # DO Functions project config
  packages/
    process-images/
      process/
        __main__.py              # Main function entry point
        spaces_client.py         # Fetch from / upload to Spaces
        valkey_client.py         # Consume from Valkey queue
        inference_client.py      # Call DO Serverless Inferencing
        output_formatter.py      # Format structured .txt output
      requirements.txt           # Python dependencies
      build.sh                   # Build script if needed
```

**Serverless Project Structure (`project.yml`):**
```yaml
packages:
  - name: process-images
    functions:
      - name: process
        runtime: python:3.11
        main: process/__main__.py
        timeout: 60000
        memory: 512
        triggers:
          - name: every-10-seconds
            type: scheduler
            cron: "*/10 * * * * *"
```

---

**Document History:**
- v1.0 (2025-12-16): Initial draft addressing Ollama performance/quality issues

