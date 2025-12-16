## Relevant Files

- `macos/AppDelegate.swift` - App lifecycle and background behavior.
- `macos/Info.plist` - App metadata; LSBackgroundOnly for headless run.
- `macos/project.yml` - XcodeGen project definition for macOS target.
- `build_macos.sh` - One-step generate/build/open script for the macOS app.
- `scripts/install_launch_agent.sh` - Install LaunchAgent to run at login and keep alive.
- `scripts/uninstall_launch_agent.sh` - Remove LaunchAgent.
- `macos/Permissions/ScreencapturePermissions.swift` - Request/verify macOS screen recording permissions. (DELETED)
- `macos/Capture/DisplayEnumerator.swift` - Enumerate visible/active displays; filter out mirrored, asleep, or inactive displays.
- `macos/Capture/ScreenCaptureService.swift` - Capture PNG screenshots with timestamped filenames (YYYYMMDD-HHMMSS-<display>.png).
- `macos/Scheduling/CaptureScheduler.swift` - Fixed-interval scheduler (default 10 seconds, configurable).
- `macos/Extraction/OCRService.swift` - OCR wrapper to extract raw text from images.
- `macos/Extraction/LlmExtractionService.swift` - Local Ollama (GPT-OSS) context extraction and metadata detection.
- `macos/Output/TextFormatter.swift` - Writes structured `.txt` files per PRD schema.
- `macos/Storage/LocalStorage.swift` - Flat layout storage manager; saves images and text files to configured directory.
- `macos/Upload/SpacesClient.swift` - S3-compatible client for DigitalOcean Spaces uploads.
- `macos/Observability/Logger.swift` - Local logging for capture, extraction, and upload events.
- `macos/Config/Config.swift` - Configuration loader (interval seconds, Spaces bucket/creds, paths).
- `macos/Config/config.example.json` - Example configuration file.
- `macosTests/` - Unit tests for non-UI services using XCTest.
- `scripts/validate_kb_ingestion.sh` - Optional script to smoke-test KB ingestion via Spaces listing/search.
- `README.md` - Setup and run instructions, permissions guidance.

### Notes

- Target latest macOS (e.g., Sonoma) with best-effort support for the prior release.
- Keep security/redaction out of scope for MVP per PRD; store config in a simple file.
- Focus tests on service logic (scheduler, file naming, formatting, retry logic).

## Tasks

- [x] 1.0 Initialize macOS background app and permissions
  - [x] 1.1 Scaffold a minimal macOS background app project (no visible UI)
  - [x] 1.2 Add login item / keep-alive behavior for background execution
  - [x] 1.3 Implement screen recording permission request and status checks
  - [x] 1.4 Handle permission denial gracefully; retry path and logging
  - [x] 1.5 Create `Config.swift` and load `config.json` (with defaults)

- [x] 2.0 Implement screen capture for active displays with fixed-interval scheduler
  - [x] 2.1 Implement `CaptureScheduler` (default 10s, configurable seconds)
  - [x] 2.2 Enumerate visible/active displays only; ignore hidden desktops/spaces
  - [x] 2.3 Capture PNG images with timestamped filenames per display
  - [x] 2.4 Persist images via `LocalStorage` in flat layout
  - [x] 2.5 Log capture events and durations

- [x] 3.0 Implement local extraction pipeline (OCR + Ollama) and context detection
  - [x] 3.1 Implement `OCRService` to extract full text from images
  - [x] 3.2 Implement `LlmExtractionService` (Ollama GPT-OSS) for context hints
  - [x] 3.3 Derive app/window title if available; collect URL-like candidates
  - [x] 3.4 Record processing metadata: model name/version, durations, confidence
  - [x] 3.5 Ensure failures are logged; retry OCR/LLM once then continue

- [ ] 4.0 Implement structured `.txt` output and flat local storage layout
  - [x] 4.1 Implement `TextFormatter` to output required sections and keys
  - [x] 4.2 Ensure UTF-8 encoding, deterministic ordering, and stable field names
  - [x] 4.3 Name `.txt` files to match image timestamp + display suffix
  - [x] 4.4 Write `.txt` files adjacent to images in flat layout
  - [ ] 4.5 Add basic validator for `.txt` schema in tests

- [ ] 5.0 Implement DigitalOcean Spaces upload with immediate sync and retry/backoff
  - [ ] 5.1 Implement `SpacesClient` using S3-compatible SDK
  - [ ] 5.2 Upload `.txt` immediately after creation; do not upload images
  - [ ] 5.3 Use date-partitioned keys: `captures/YYYY/MM/DD/<timestamp>_display-<n>.txt`
  - [ ] 5.4 Implement retry with exponential backoff; surface final failures in logs
  - [ ] 5.5 Add a small queue to avoid blocking the capture loop

- [ ] 6.0 Add local logging/metrics and basic configuration handling
  - [ ] 6.1 Implement `Logger` with log levels and timestamps
  - [ ] 6.2 Log capture, extraction, upload events and sizes/durations
  - [ ] 6.3 Log capture→text latency and upload latency
  - [ ] 6.4 Document log locations and rotation approach (if any)
  - [ ] 6.5 Finalize `config.example.json` and README setup instructions

- [ ] 7.0 Validate Gradient KB ingestion path and document setup steps
  - [ ] 7.1 Set Spaces bucket, region, and permissions; confirm writes
  - [ ] 7.2 Confirm KB indexing of uploaded `.txt` via console or script
  - [ ] 7.3 Document the agent configuration referencing the KB
  - [ ] 7.4 Record observed indexing latency and any caveats


