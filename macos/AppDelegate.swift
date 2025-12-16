import Cocoa
import CoreGraphics
import ScreenCaptureKit
import OSLog

class AppDelegate: NSObject, NSApplicationDelegate, CaptureSchedulerDelegate {
    private var scheduler: CaptureScheduler?
    private var storage: LocalStorage?
    
    // Serial queue to ensure only one LLM request runs at a time.
    private let llmQueue = DispatchQueue(label: "com.wadewegner.remembereverything.llmQueue")
    private var isLlmProcessing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Write startup probe FIRST to confirm we're called
        do { try "probe".write(toFile: "/tmp/RememberEverything-startup-probe", atomically: true, encoding: .utf8) } catch { }
        FileLogger.log("[Probe] startup-marker-1")
        NSLog("[Probe] applicationDidFinishLaunching called")
        
        // Load config at startup
        _ = AppConfig.shared
        Log.app.info("launched; interval=\(AppConfig.shared.current.captureIntervalSeconds, privacy: .public)")
        NSLog("[App] launched; interval=%d", AppConfig.shared.current.captureIntervalSeconds)
        FileLogger.log("[App] launched; interval=\(AppConfig.shared.current.captureIntervalSeconds)")
        
        // Initialize local storage
        do {
            self.storage = try LocalStorage()
            FileLogger.log("[App] ✓ Initialized storage at: \(self.storage!.path)")
        } catch {
            Log.app.error("Failed to initialize storage: \(error.localizedDescription, privacy: .public)")
            NSLog("[App] ✗ Failed to initialize storage: %@", error.localizedDescription)
            FileLogger.log("[App] ✗ Failed to initialize storage: \(error.localizedDescription)")
            FileLogger.log("[App] → Captures will continue but images will not be saved")
        }
        
        // Trigger a permission prompt if the app doesn't have access yet.
        // This is fire-and-forget; we don't block on the result.
        // The actual check happens synchronously in the capture service.
        CGRequestScreenCaptureAccess()
        
        // Log startup messages
        FileLogger.log("[App] Ready to capture")
        FileLogger.log("[App] NOTE: For full window capture, ensure Screen Recording permission is granted")
        FileLogger.log("[App] → If prompted for permission, grant it in System Settings and then restart the app")

        // Start scheduler
        let interval = AppConfig.shared.current.captureIntervalSeconds
        let scheduler = CaptureScheduler(intervalSeconds: interval)
        scheduler.delegate = self
        scheduler.start()
        self.scheduler = scheduler
        NSLog("[Scheduler] started @ %ds", interval)
        FileLogger.log("[Scheduler] started @ \(interval)s")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // MARK: - CaptureSchedulerDelegate
    func schedulerDidTick(_ scheduler: CaptureScheduler) {
        Log.scheduler.info("tick")
        NSLog("[Scheduler] tick")
        FileLogger.log("[Scheduler] tick")
        
        // Enumerate displays for capture
        let displays = DisplayEnumerator.enumerateActiveDisplays()
        if displays.isEmpty {
            FileLogger.log("[Scheduler] No displays to capture")
            return
        }
        
        FileLogger.log("[Scheduler] Capturing \(displays.count) display(s)")
        
        // Capture screenshots
        let results = ScreenCaptureService.captureDisplays(displays)
        
        if results.isEmpty {
            FileLogger.log("[Scheduler] ⚠️ No captures succeeded")
            return
        }
        
        FileLogger.log("[Scheduler] ✓ Captured \(results.count) screenshot(s)")
        
        // Persist images to disk
        guard let storage = self.storage else {
            FileLogger.log("[Scheduler] ⚠️ Storage not initialized - images not saved")
            return
        }
        
        for result in results {
            do {
                let writeResult = try storage.writeImage(result.imageData, filename: result.filename)
                FileLogger.log("[Scheduler]   → Saved: \(writeResult.filename) (\(result.formattedSize))")
                
                // --- Start Parallel Extraction ---
                self.processImage(captureResult: result)
                
            } catch {
                Log.scheduler.error("Failed to save \(result.filename, privacy: .public): \(error.localizedDescription, privacy: .public)")
                FileLogger.log("[Scheduler]   ✗ Failed to save \(result.filename): \(error.localizedDescription)")
            }
        }
    }
    
    // MARK: - Helper Methods
    
    /// Kicks off the parallel OCR and LLM extraction process for a captured image.
    private func processImage(captureResult: ScreenCaptureService.CaptureResult) {
        let group = DispatchGroup()
        
        var ocrResult: Result<OCRService.OCRResult, OCRService.OCRError>?
        var llmResult: Result<LlmExtractionService.ExtractionResult, LlmExtractionService.LlmError>?
        
        // --- Task 1: Perform OCR (fast, runs immediately) ---
        group.enter()
        OCRService.performOCR(on: captureResult.imageData) { result in
            ocrResult = result
            group.leave()
        }
        
        // --- Task 2: Perform LLM Context Extraction (slow, runs serially) ---
        group.enter()
        // Add to our serial queue to prevent overwhelming Ollama
        llmQueue.async {
            LlmExtractionService.extractContext(from: captureResult.imageData) { result in
                llmResult = result
                group.leave()
            }
        }
        
        // --- After both tasks complete, format and write the text file ---
        group.notify(queue: .main) {
            self.writeStructuredTextFile(
                ocrResult: ocrResult,
                llmResult: llmResult,
                captureResult: captureResult
            )
        }
    }
    
    /// Writes a structured .txt file for the capture using results from both services.
    private func writeStructuredTextFile(
        ocrResult: Result<OCRService.OCRResult, OCRService.OCRError>?,
        llmResult: Result<LlmExtractionService.ExtractionResult, LlmExtractionService.LlmError>?,
        captureResult: ScreenCaptureService.CaptureResult
    ) {
        guard let storage = self.storage else {
            FileLogger.log("[TextFormatter] ⚠️ Storage not initialized - text file not written")
            return
        }
        
        // Handle LLM results
        let llmContext: LlmExtractionService.ExtractionResult
        switch llmResult {
        case .success(let context):
            llmContext = context
            FileLogger.log("[LLM] ✓ Combined context for \(captureResult.filename)")
        case .failure(let error):
            FileLogger.log("[LLM] ✗ Using default context for \(captureResult.filename) due to error: \(error)")
            // Create a default context on failure
            llmContext = .init(applicationContext: "Unknown", windowTitle: nil, processingDuration: 0, modelName: "failed")
        case .none:
            FileLogger.log("[LLM] ✗ LLM result was nil, using default context.")
            llmContext = .init(applicationContext: "Unknown", windowTitle: nil, processingDuration: 0, modelName: "failed")
        }
        
        // Handle OCR results
        let ocrText: String
        switch ocrResult {
        case .success(let result):
            ocrText = result.fullText
            FileLogger.log("[OCR] ✓ Combined text for \(captureResult.filename) (\(ocrText.count) chars)")
        case .failure(let error):
            FileLogger.log("[OCR] ✗ No text for \(captureResult.filename) due to error: \(error)")
            ocrText = "" // Default to empty text on failure
        case .none:
            FileLogger.log("[OCR] ✗ OCR result was nil, using empty text.")
            ocrText = ""
        }
        
        let captureInterval = AppConfig.shared.current.captureIntervalSeconds
        
        let formattedText = TextFormatter.format(
            llmContext: llmContext,
            ocrText: ocrText,
            captureTimestamp: captureResult.timestamp,
            displayId: captureResult.displayInfo.id,
            displayName: captureResult.displayInfo.name,
            captureIntervalSeconds: captureInterval
        )
        
        do {
            let textURL = try TextFormatter.write(formattedText, to: storage.directoryURL)
            FileLogger.log("[TextFormatter] ✓ Wrote text file: \(formattedText.filename) → \(textURL.path)")
            Log.storage.info("Wrote text file: \(formattedText.filename, privacy: .public)")
        } catch {
            FileLogger.log("[TextFormatter] ✗ Failed to write text file \(formattedText.filename): \(error.localizedDescription)")
            Log.storage.error("Failed to write text file: \(error.localizedDescription, privacy: .public)")
        }
    }
}




