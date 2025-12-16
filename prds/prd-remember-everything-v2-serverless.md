## PRD: Remember Everything v2 - Serverless Processing Architecture

### 1. Introduction / Overview

This PRD describes the evolution from v1 (local Ollama processing) to v2 (serverless cloud processing). The macOS app is simplified to focus on **capture and upload**, while a separate serverless function handles **LLM-based context extraction** in the cloud.

**Current State (v1 - Partially Complete):**
- ✅ macOS background app running on fixed interval (10s default)
- ✅ Screen capture using ScreenCaptureKit (with Screen Recording permissions)
- ✅ Native macOS OCR using Vision framework
- ✅ Local storage of screenshots and structured text
- ✅ Image resizing for LLM optimization
- ⚠️ Ollama integration (working but too slow/unreliable for production)
- ❌ Upload to DigitalOcean Spaces (not implemented)

**Target State (v2 - This PRD):**
- macOS app captures screenshots and extracts text via native OCR
- Both **raw image** and **OCR text** are uploaded to DigitalOcean Spaces ("raw" bucket)
- A task queue triggers a serverless function (DigitalOcean Functions or similar)
- Serverless function fetches raw data, processes via LLM (DigitalOcean serverless inferencing), and produces structured output
- Structured output is stored in a second Spaces bucket ("processed" bucket)
- Gradient AI Knowledge Base indexes the processed bucket for retrieval

### 2. Goals

- **Simplify the macOS app**: Focus on reliable capture, OCR, and upload; remove complex local LLM processing
- **Improve processing quality**: Use more powerful cloud-based LLM models via DigitalOcean serverless inferencing
- **Improve performance**: Offload heavy LLM work to serverless infrastructure; keep macOS app lightweight
- **Enable iteration**: Decouple LLM processing from the client app, allowing independent updates to the processing pipeline
- **Preserve raw data**: Store immutable raw captures (image + OCR) separately from processed data for reprocessing or auditing

### 3. User Stories

- As a macOS user, I want the app to capture and upload my screen data quickly without slowing down my machine
- As the system designer, I want to iterate on LLM prompts and models without rebuilding/redeploying the macOS app
- As a user, I want access to both raw captures (for privacy/audit) and processed, searchable data (for KB queries)
- As a developer, I want clear separation between capture (client) and processing (cloud) for easier debugging and monitoring

### 4. Functional Requirements

#### 4.1 macOS App Changes (from v1 to v2)

**Remove:**
- All Ollama integration code (`LlmExtractionService.swift`)
- Ollama configuration (`Config.swift` ollama section)
- LLM-related logging and metrics

**Keep:**
- Screen capture via ScreenCaptureKit
- Native OCR via Vision framework (`OCRService.swift`)
- Local storage of images (`.png` or `.jpg`)
- Structured text formatting (modified schema, see 4.5)
- Scheduling and permission handling

**Add:**
- Upload service for DigitalOcean Spaces
- Upload **both** the image file and a metadata JSON file per capture
- Retry logic with exponential backoff for upload failures
- Local queue for pending uploads (in case of network outage)

#### 4.2 Upload Format

For each screenshot capture, upload **two files** to the **raw bucket**:

1. **Image file**: `YYYYMMDDTHHMMSSZ_display-<n>.jpg`
   - Original or lightly compressed screenshot
   - JPEG format for smaller size (80% quality)

2. **Metadata JSON file**: `YYYYMMDDTHHMMSSZ_display-<n>.json`
   - Contains:
     - `timestamp_utc`: ISO 8601 timestamp
     - `display_id`: Display identifier
     - `retina_scale`: Scale factor (e.g., 2.0 for Retina)
     - `ocr_text`: Full text extracted by native OCR
     - `ocr_duration_ms`: Time taken for OCR processing
     - `image_dimensions`: `{ width: 1512, height: 982 }`
     - `image_file`: Filename of the corresponding image
     - `app_version`: macOS app version
     - `macos_version`: OS version

**S3 Key Layout (raw bucket):**
```
captures/raw/YYYY/MM/DD/YYYYMMDDTHHMMSSZ_display-<n>.jpg
captures/raw/YYYY/MM/DD/YYYYMMDDTHHMMSSZ_display-<n>.json
```

#### 4.3 Upload Service Requirements

- Use AWS SDK for S3-compatible API (DigitalOcean Spaces)
- Upload immediately after OCR completes
- On transient failure (network, 5xx), retry with exponential backoff (initial: 2s, max: 60s, max attempts: 5)
- On permanent failure (4xx), log error locally and move to dead-letter queue
- Log upload events: timestamp, file size, duration, success/failure, retry count
- Maintain a local SQLite database or JSON file to track upload status for resumption after app restart

#### 4.4 Local Storage Changes

- Continue storing images locally for immediate reference/debugging
- Optionally store metadata JSON locally (mirroring what's uploaded)
- **No longer** generate `.txt` files locally (processing happens in the cloud)
- Local retention: keep files until user manually deletes or configures auto-cleanup (future enhancement)

#### 4.5 Structured Metadata Schema (JSON)

```json
{
  "version": "2.0",
  "timestamp_utc": "2025-10-03T14:32:10Z",
  "capture": {
    "display_id": 0,
    "retina_scale": 2.0,
    "image_dimensions": {
      "width": 1512,
      "height": 982
    },
    "image_file": "20251003T143210Z_display-0.jpg"
  },
  "ocr": {
    "text": "Full extracted text...",
    "duration_ms": 245,
    "confidence": 0.95
  },
  "client": {
    "app_version": "2.0.0",
    "macos_version": "14.5",
    "capture_interval_seconds": 10
  }
}
```

#### 4.6 Serverless Processing Pipeline (Out of Scope for macOS App, Documented Here for Completeness)

**Trigger:**
- S3 bucket notification when a new `.json` file is uploaded to the raw bucket
- Or: Periodic polling by a serverless function

**Processing Steps:**
1. Fetch the `.json` metadata and corresponding `.jpg` image from the raw bucket
2. Send both the image (base64 or URL) and OCR text to DigitalOcean serverless inferencing endpoint
3. Prompt the LLM to:
   - Analyze the image and OCR text together
   - Extract structured context: application name, window title, URL candidates, activity description
   - Identify entities: names, organizations, emails (optional)
   - Validate and enrich the OCR text
4. Format the LLM response into a final structured `.txt` or `.json` file
5. Upload the processed file to the **processed bucket**
6. Log processing events (duration, model used, success/failure)

**Processed File Schema (example `.txt`):**
```
meta:
  timestamp_utc: 2025-10-03T14:32:10Z
  capture_interval_seconds: 10
  display_id: 0
  retina_scale: 2.0

source:
  app_name: Google Chrome
  window_title: Remember Everything PRD - Google Docs
  url_candidates: docs.google.com/document/...

text:
  [Full validated/corrected text from LLM]

entities:
  names: []
  orgs: []
  emails: []

processing:
  model_name: gpt-4-vision
  model_version: 2024-10
  extraction_duration_ms: 3200
  ocr_duration_ms: 245
  total_duration_ms: 3445
```

**S3 Key Layout (processed bucket):**
```
captures/processed/YYYY/MM/DD/YYYYMMDDTHHMMSSZ_display-<n>.txt
```

#### 4.7 Gradient AI Knowledge Base Integration

- Configure the **processed bucket** as the source for the Gradient AI Knowledge Base
- KB ingests `.txt` files as they arrive
- Indexing and querying handled by Gradient/OpenSearch (external to this PRD)

### 5. Non-Goals (Out of Scope)

- **Serverless function implementation**: This PRD describes the interface/contract, but the function code is a separate component
- **Query UX**: CLI or menubar for searching the KB is still out of scope
- **Security/encryption**: Encryption at rest, redaction, etc. are deferred
- **Real-time processing**: Near-real-time is acceptable; sub-second latency is not required
- **Multi-user support**: Single-user macOS app for now

### 6. Design Considerations

#### 6.1 Why Two Buckets?

- **Raw bucket**: Immutable source of truth; allows reprocessing with different models/prompts
- **Processed bucket**: Clean, structured data for KB ingestion; decouples capture from processing

#### 6.2 Upload Reliability

- Local queue ensures no data loss during network outages
- Exponential backoff prevents thundering herd on transient failures
- Dead-letter queue for investigation of permanent failures

#### 6.3 Cost Optimization

- Compress images before upload (JPEG 80% quality)
- Serverless functions only run when triggered by new uploads
- No continuous local LLM model loading/unloading

#### 6.4 Privacy

- All data stays within user's DigitalOcean account
- No third-party services (beyond DigitalOcean)
- User controls retention policies on Spaces buckets

### 7. Technical Considerations

#### 7.1 macOS App Stack (No Changes)

- Swift 5.9+
- macOS 12.3+ (for ScreenCaptureKit)
- XcodeGen for project management
- OSLog for structured logging

#### 7.2 Upload SDK

- Use `AWSS3` Swift SDK (S3-compatible with Spaces)
- Or: Use URLSession with S3 REST API directly
- Configuration: endpoint, region, bucket, access key, secret key

#### 7.3 Configuration File (`config.json`)

```json
{
  "captureIntervalSeconds": 10,
  "dataDirectory": "~/RememberEverything/data",
  "spaces": {
    "endpoint": "https://nyc3.digitaloceanspaces.com",
    "region": "nyc3",
    "rawBucket": "remember-everything-raw",
    "accessKeyId": "DO000...",
    "secretAccessKey": "..."
  },
  "upload": {
    "retryInitialDelaySeconds": 2,
    "retryMaxDelaySeconds": 60,
    "retryMaxAttempts": 5
  }
}
```

#### 7.4 Serverless Processing (Separate Component)

- Platform: DigitalOcean Functions (Node.js or Python)
- Trigger: S3 bucket notification or CloudWatch-like event
- LLM: DigitalOcean serverless inferencing (GPU-backed models)
- Deployment: Separate from macOS app; versioned independently

### 8. Migration Path (v1 → v2)

#### Phase 1: Remove Ollama (Immediate)
- Remove `LlmExtractionService.swift`
- Remove Ollama config from `Config.swift` and `config.example.json`
- Update `AppDelegate.swift` to only run OCR (skip LLM processing)
- Update local text output to be a simple JSON metadata file (not full `.txt` schema)

#### Phase 2: Implement Upload (Next)
- Add DigitalOcean Spaces SDK or implement S3-compatible upload
- Upload image + metadata JSON after OCR completes
- Implement retry logic and local queue
- Add upload logging and metrics

#### Phase 3: Serverless Function (Separate Work)
- Implement serverless function to process raw bucket files
- Integrate with DigitalOcean serverless inferencing
- Output structured `.txt` to processed bucket
- Configure Gradient KB to index processed bucket

#### Phase 4: End-to-End Testing
- Verify capture → upload → processing → KB ingestion pipeline
- Monitor latencies, error rates, costs
- Tune LLM prompts and processing logic

### 9. Acceptance Criteria

#### macOS App (v2)
1. ✅ Captures screens every 10 seconds (already working)
2. ✅ Extracts text via native OCR (already working)
3. ✅ Saves images locally (already working)
4. ✅ Uploads image + metadata JSON to raw bucket within 5 seconds of capture
5. ✅ Retries failed uploads with exponential backoff
6. ✅ Logs all capture, OCR, and upload events locally
7. ✅ No Ollama dependencies remain

#### Serverless Processing (Separate Component)
1. ✅ Triggered by new `.json` files in raw bucket
2. ✅ Processes image + OCR text via LLM within 30 seconds
3. ✅ Outputs structured `.txt` to processed bucket
4. ✅ Logs processing events and failures

#### End-to-End
1. ✅ Capture-to-KB latency (p95) < 60 seconds
2. ✅ Upload success rate ≥ 99% over 24 hours
3. ✅ Processing success rate ≥ 95% over 24 hours

### 10. Success Metrics

- **macOS app performance**: Capture + OCR + upload < 5 seconds (p95)
- **Upload reliability**: < 1% permanent failures over 7 days
- **Serverless processing**: < 30 seconds per capture (p95)
- **End-to-end latency**: Capture to searchable in KB < 60 seconds (p95)
- **Cost**: < $0.01 per capture (serverless compute + storage)

### 11. Open Questions

- **Serverless platform**: DigitalOcean Functions vs AWS Lambda vs custom container?
- **LLM model choice**: GPT-4 Vision, Claude 3.5 Sonnet, or DigitalOcean-native models?
- **Bucket lifecycle**: Auto-delete raw files after 30 days? Keep indefinitely?
- **Dead-letter queue**: How to surface/alert on permanent failures?
- **Monitoring**: CloudWatch/Datadog/custom for serverless function observability?

### 12. Dependencies

- DigitalOcean Spaces account and API credentials
- DigitalOcean serverless inferencing access (beta/GA status?)
- Gradient AI Knowledge Base setup and configuration

---

## Appendix: Current Codebase Structure (v1)

```
macos/
  AppDelegate.swift          # Main app logic; orchestrates capture, OCR, (LLM)
  main.swift                 # Entry point
  
  Capture/
    ScreenCaptureService.swift  # ScreenCaptureKit + fallback
    CaptureScheduler.swift      # Fixed-interval timer
  
  Extraction/
    OCRService.swift            # Native Vision framework OCR ✅
    LlmExtractionService.swift  # Ollama integration ❌ (to be removed)
  
  Storage/
    LocalStorage.swift          # Save images/files locally ✅
  
  Output/
    TextFormatter.swift         # Format structured .txt ⚠️ (to be replaced with JSON)
  
  Config/
    Config.swift                # App configuration ⚠️ (update schema)
    config.example.json         # Example config
  
  Observability/
    Logger.swift                # OSLog categories ✅
    FileLogger.swift            # Local file logging ✅

build_macos.sh                # Build and install script ✅
README.md                     # Documentation
```

## Appendix: What Needs to Change

### Files to Remove:
- `macos/Extraction/LlmExtractionService.swift`

### Files to Modify:
- `macos/AppDelegate.swift`: Remove LLM processing, add upload logic
- `macos/Config/Config.swift`: Remove ollama config, add spaces config with rawBucket
- `macos/Config/config.example.json`: Update schema
- `macos/Output/TextFormatter.swift`: Replace with `MetadataFormatter.swift` (output JSON)
- `macos/Observability/Logger.swift`: Add upload logging category
- `README.md`: Update for v2 architecture

### Files to Add:
- `macos/Upload/SpacesUploadService.swift`: S3-compatible upload service
- `macos/Upload/UploadQueue.swift`: Local queue for retry logic
- Dependencies: AWS SDK or custom S3 client

### External Components (Separate Repos/Projects):
- Serverless function code (Node.js/Python)
- Infrastructure-as-code (Terraform/Pulumi) for Spaces buckets, functions, KB





