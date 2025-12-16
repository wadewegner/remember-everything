# Architecture Overview

Remember Everything captures your screen, processes it with AI, and makes it searchable.

## System Diagram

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
│   BRPOP from Valkey → fetch image from Spaces → call Vision AI              │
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

## Component Details

### macOS App

The macOS app is a lightweight capture-and-upload client:

| Component | Purpose |
|-----------|---------|
| `AppDelegate` | Main loop: capture → save → upload → queue |
| `ScreenCaptureService` | Captures screenshots using ScreenCaptureKit |
| `DisplayEnumerator` | Finds active displays to capture |
| `SpacesUploadService` | Uploads JPEG images to DO Spaces |
| `ValkeyService` | Pushes queue messages for processing |
| `UploadQueue` | Manages retry logic and persists pending uploads |

### Serverless Function

The function processes images on a 10-second schedule:

| Module | Purpose |
|--------|---------|
| `__main__.py` | Entry point; orchestrates processing |
| `valkey_client.py` | Consumes messages from queue |
| `spaces_client.py` | Downloads images, uploads results |
| `inference_client.py` | Calls DO Serverless Inferencing API |
| `output_formatter.py` | Formats structured text output |

### Data Flow

1. **Capture**: Screenshot taken every 10 seconds
2. **Save**: PNG saved locally for backup
3. **Upload**: JPEG (80% quality) uploaded to Spaces
4. **Queue**: Message pushed to Valkey with image key
5. **Process**: Function consumes message, downloads image
6. **Inference**: Vision model extracts text and context
7. **Store**: Structured `.txt` uploaded to processed bucket
8. **Index**: Knowledge Base ingests new files
9. **Query**: User asks agent about past activities

## File Formats

### Queue Message
```json
{
  "image_key": "uploads/2025/12/16/20251216T143210Z-display-0.jpg",
  "timestamp": "2025-12-16T14:32:10.123Z",
  "attempt": 1
}
```

### Processed Output (.txt)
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
User is editing a product requirements document.

=== entities ===
key_entities: Google Docs, Remember Everything

=== text ===
[Full text extracted from screenshot]

=== processing ===
model_name: openai-gpt-5
inference_duration_ms: 2800
processed_at: 2025-12-16T14:32:45.678Z
```

