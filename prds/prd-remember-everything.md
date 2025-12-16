## PRD: Remember Everything (MVP)

### 1. Introduction / Overview

Remember Everything is a macOS background app that periodically captures screenshots of the currently visible desktops (active screens only), extracts text and contextual cues locally using Ollama with a GPT-OSS model, and stores both the images (local only) and structured text (local + uploaded to DigitalOcean Spaces). A DigitalOcean Gradient AI Knowledge Base indexes the uploaded text to enable a retrieval-augmented agent to answer questions about what was on screen in the past. This MVP focuses on capture, extraction, local storage, and upload. Query UX is out of scope.

### 2. Goals

- Provide fast, automatic capture of visible screens at a configurable fixed interval (default 10 seconds).
- Extract searchable text and light context (app/window title/URL-like data) from each screenshot locally using Ollama.
- Persist original images locally and write a consistent, structured `.txt` record per screenshot.
- Immediately upload the `.txt` records to DigitalOcean Spaces for indexing by a Gradient AI Knowledge Base.
- Enable reliable recall later through the agent (agent setup is assumed external to this MVP).
- Make basic performance and operational metrics observable via local logs.

### 3. User Stories

- As an individual macOS user, I want the app to run silently in the background and capture what I see every N seconds so that I can recall information later without manual steps.
- As the initial primary user, I want the extracted text to include app/window context (e.g., Slack, Google Docs, URL-like strings) so I can understand where the content came from.
- As a user, I want each capture to produce a structured `.txt` file and a local image, so my data is both human-readable and programmatically indexable.
- As a user, I want the text uploaded immediately to my Spaces bucket so my knowledge base stays up-to-date.
- As a user, I want local logs of capture, extraction, upload, and indexing signals so I can verify the system is working and gauge performance.

### 4. Functional Requirements

1. macOS background process
   1.1 Runs on login and continues in the background without a visible UI.
   1.2 Requests and persists any OS permissions required for screen capture.

2. Screen capture
   2.1 Captures screenshots of all currently visible/active screens only (no non-active desktops/spaces).
   2.2 Uses a fixed-interval scheduler with a configurable period in seconds.
   2.3 Default interval is 10 seconds; user-editable via a simple config file or settings artifact.
   2.4 File format: PNG (or lossless equivalent) saved locally.

3. Local extraction (Ollama, GPT-OSS)
   3.1 For each screenshot, run local OCR/LLM extraction using Ollama (GPT-OSS model).
   3.2 Extract:
       - Full recognized text
       - Timestamp (UTC)
       - App name/process (if derivable), window title if available
       - URL-like strings and source hints (e.g., Slack, Google Docs)
       - Display identifier and scale (e.g., Retina)
   3.3 No redaction in MVP.
   3.4 No security controls in MVP beyond defaults.

4. Structured text output (.txt)
   4.1 Create one `.txt` file per screenshot with consistent sections and keys.
   4.2 Required sections (order shown):
       - meta: timestamp_utc, capture_interval_seconds, display_ids, retina_scale_info
       - source: app_name, window_title, url_candidates[]
       - text: full_ocr_text
       - entities (optional): names, orgs, emails (if detected by model)
       - processing: model_name, model_version, extraction_duration_ms, ocr_confidence_estimate
   4.3 Encoding: UTF-8; newline-separated key: value lines; arrays comma-separated or line-per-entry.

5. Local storage layout
   5.1 Flat structure with timestamped filenames under a single root directory (e.g., `~/RememberEverything/data/`).
   5.2 Filenames:
       - Image: `YYYYMMDDTHHMMSSZ_display-<n>.png`
       - Text:  `YYYYMMDDTHHMMSSZ_display-<n>.txt`
   5.3 Image and text for the same capture share the same base timestamp and display suffix.
   5.4 Retention: keep files indefinitely until user deletes (no automatic pruning in MVP).

6. Upload to DigitalOcean Spaces (S3-compatible)
   6.1 Immediately upload each `.txt` file after successful extraction.
   6.2 Do not upload images in MVP.
   6.3 S3 key layout mirrors local flat naming (e.g., `captures/YYYY/MM/DD/<timestamp>_display-<n>.txt`).
   6.4 On transient upload failure, retry with exponential backoff; log failures locally.

7. Gradient AI Knowledge Base integration (assumed external setup)
   7.1 The Spaces bucket is configured as a source for a Gradient AI Knowledge Base (OpenSearch under the hood).
   7.2 The KB ingests new `.txt` records as they arrive.
   7.3 This PRD does not cover agent or query UX; it assumes they exist or will be configured separately.

8. Observability and metrics (local logs only)
   8.1 Log capture events (timestamp, displays captured, file paths, duration).
   8.2 Log extraction events (model, duration, confidence if available, text bytes).
   8.3 Log upload events (object key, size, success/failure, retries).
   8.4 Log KB indexing confirmation if a webhook or pollable signal is available; otherwise log upload-only.
   8.5 No telemetry leaves the machine beyond the `.txt` uploads.

### 5. Non-Goals (Out of Scope for MVP)

- Query UX (CLI or menubar) is out of scope; will be built later.
- Security features (encryption at rest, passcode/Touch ID) are out of scope.
- Redaction of any kind (automatic or manual) is out of scope.
- External data connectors (Slack API, Google Docs API, etc.) are out of scope.
- Capturing non-visible desktops/spaces is out of scope (only capture what is currently visible on active screens).
- Region selection, annotation, editing, or image processing beyond capture is out of scope.

### 6. Design Considerations (Optional)

- macOS capture: Use approved screen capture APIs and handle required permissions gracefully (one-time prompts).
- Multi-display: Iterate displays and capture only those visible/active. Do not switch spaces or activate hidden desktops.
- Retina/HiDPI: Record scale factors to aid later text interpretation.
- Scheduling: Prefer a single timer driving per-display captures to keep captures in sync across displays.
- Resource usage: Keep CPU usage reasonable during extraction; extraction can run concurrently per display if it does not starve capture.
- Failure modes: If extraction fails, still keep the raw image and log the error; retry extraction once before giving up.

### 7. Technical Considerations (Optional)

- Local LLM: Use Ollama with a GPT-OSS-capable model. The exact model and parameters should be recorded in the `.txt` processing section.
- OCR: May leverage a dedicated OCR step before/alongside LLM to improve fidelity; record confidence metrics if available.
- Config: A simple config file (e.g., `config.json` or `.env`) defines interval seconds and Spaces credentials/bucket name.
- File permissions: Ensure the app can write to the configured data directory and handle disk full conditions gracefully.
- Spaces bucket layout: Use date-partitioned prefixes for efficient lifecycle and manual inspection.
- KB ingestion: If an indexing delay can be observed (e.g., via listing/search), log latency from upload to searchable.
- macOS version: Target latest macOS releases (e.g., Sonoma or newer); best-effort support for one prior release.

### 8. Acceptance Criteria

1. Capture cadence
   - Given default settings, the app captures visible screens approximately every 10 seconds (±1s drift) and writes image files.

2. Structured text output
   - For each image, a corresponding `.txt` file is created with the required sections and fields populated where available.

3. Local-only processing
   - No image data is uploaded; only `.txt` files are uploaded to Spaces.

4. Immediate upload
   - Each `.txt` file is uploaded within a few seconds of creation; on network loss, retries occur and success is logged later.

5. Basic context extraction
   - Where present on-screen, the `.txt` includes app/window hints and URL-like candidates derived from the content.

6. Logging
   - Local logs show capture, extraction, and upload events with timestamps and durations. A simple review of logs makes performance understandable without caps.

### 9. Success Metrics

- Capture-to-text latency (p50/p95) is logged; typical p50 under a few seconds on a modern Mac.
- Upload success rate ≥ 99% over 24 hours in normal network conditions (retries allowed).
- Extraction coverage: ≥ 90% of captures produce non-empty text.
- Zero images uploaded in MVP.

### 10. Open Questions

- Exact GPT-OSS model choice and parameters for Ollama.
- Minimum macOS version: default to latest (e.g., macOS 14+); confirm if 13 should be supported.
- Spaces bucket naming and region; lifecycle rules (none in MVP, but plan later?).
- Detailed schema of `.txt` sections (keys and formatting) — finalize field names.
- Future security posture (encryption at rest, auth) and redaction roadmap.
- Licensing (open/closed/hybrid) and branding beyond the working name.


