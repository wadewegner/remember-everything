import Cocoa
import CoreGraphics
import ScreenCaptureKit
import OSLog

class AppDelegate: NSObject, NSApplicationDelegate, CaptureSchedulerDelegate {
    private var scheduler: CaptureScheduler?
    private var storage: LocalStorage?
    private var uploadService: SpacesUploadService?
    private var valkeyService: ValkeyService?
    private var uploadQueue: UploadQueue?
    private var imageComparator: ImageComparator?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Write startup probe FIRST to confirm we're called
        do { try "probe".write(toFile: "/tmp/RememberEverything-startup-probe", atomically: true, encoding: .utf8) } catch { }
        FileLogger.log("[Probe] startup-marker-1")
        NSLog("[Probe] applicationDidFinishLaunching called")
        
        // Load config at startup
        _ = AppConfig.shared
        let config = AppConfig.shared.current
        Log.app.info("launched; interval=\(config.captureIntervalSeconds, privacy: .public)")
        NSLog("[App] launched; interval=%d", config.captureIntervalSeconds)
        FileLogger.log("[App] launched; interval=\(config.captureIntervalSeconds)")
        
        // Initialize local storage
        do {
            self.storage = try LocalStorage()
            FileLogger.log("[App] ✓ Initialized storage at: \(self.storage!.path)")
            Task { @MainActor in
                CaptureState.shared.log("✓ Initialized storage at: \(self.storage!.path)", type: .success)
            }
        } catch {
            Log.app.error("Failed to initialize storage: \(error.localizedDescription, privacy: .public)")
            NSLog("[App] ✗ Failed to initialize storage: %@", error.localizedDescription)
            FileLogger.log("[App] ✗ Failed to initialize storage: \(error.localizedDescription)")
            FileLogger.log("[App] → Captures will continue but images will not be saved")
            Task { @MainActor in
                CaptureState.shared.log("✗ Failed to initialize storage: \(error.localizedDescription)", type: .error)
            }
        }
        
        // Initialize image comparator for deduplication
        imageComparator = ImageComparator(
            thresholdPercent: config.changeThresholdPercent
        )
        FileLogger.log("[App] ✓ Initialized image comparator with threshold: \(config.changeThresholdPercent)%")
        Task { @MainActor in
            CaptureState.shared.log("✓ Image comparison enabled (threshold: \(String(format: "%.1f", config.changeThresholdPercent))%)", type: .success)
        }
        
        // Initialize upload services if configured
        if config.isUploadEnabled {
            uploadService = SpacesUploadService.fromConfig()
            uploadQueue = UploadQueue()
            FileLogger.log("[App] ✓ Upload to Spaces enabled")
            Task { @MainActor in
                CaptureState.shared.log("✓ Upload to Spaces enabled", type: .success)
            }
            
            if config.isValkeyConfigured {
                valkeyService = ValkeyService.fromConfig()
                FileLogger.log("[App] ✓ Valkey queue enabled")
                Task { @MainActor in
                    CaptureState.shared.log("✓ Valkey queue enabled", type: .success)
                }
            } else {
                FileLogger.log("[App] ⚠️ Valkey not configured - uploads won't be queued for processing")
                Task { @MainActor in
                    CaptureState.shared.log("⚠️ Valkey not configured - uploads won't be queued for processing", type: .warning)
                }
            }
            
            // Process any pending uploads from previous session
            processPendingUploads()
        } else {
            FileLogger.log("[App] ℹ️ Upload disabled - local storage only")
            Task { @MainActor in
                CaptureState.shared.log("ℹ️ Upload disabled - local storage only", type: .info)
            }
        }
        
        // Trigger a permission prompt if the app doesn't have access yet.
        CGRequestScreenCaptureAccess()
        
        // Log startup messages
        FileLogger.log("[App] Ready to capture")
        FileLogger.log("[App] NOTE: For full window capture, ensure Screen Recording permission is granted")
        FileLogger.log("[App] → If prompted for permission, grant it in System Settings and then restart the app")

        // Subscribe to start/stop notifications from the UI
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStartCapture),
            name: .startCapture,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStopCapture),
            name: .stopCapture,
            object: nil
        )
        
        Task { @MainActor in
            CaptureState.shared.log("Ready to capture - press Start to begin", type: .info)
        }
    }
    
    @objc private func handleStartCapture() {
        startScheduler()
    }
    
    @objc private func handleStopCapture() {
        stopScheduler()
    }
    
    private func startScheduler() {
        guard scheduler == nil else { return }
        
        let config = AppConfig.shared.current
        let interval = config.captureIntervalSeconds
        let scheduler = CaptureScheduler(intervalSeconds: interval)
        scheduler.delegate = self
        scheduler.start()
        self.scheduler = scheduler
        NSLog("[Scheduler] started @ %ds", interval)
        FileLogger.log("[Scheduler] started @ \(interval)s")
        
        Task { @MainActor in
            CaptureState.shared.startSession()
        }
    }
    
    private func stopScheduler() {
        scheduler?.stop()
        scheduler = nil
        NSLog("[Scheduler] stopped")
        FileLogger.log("[Scheduler] stopped")
        
        Task { @MainActor in
            CaptureState.shared.stopSession()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        stopScheduler()
    }

    // MARK: - CaptureSchedulerDelegate
    func schedulerDidTick(_ scheduler: CaptureScheduler) {
        Log.scheduler.info("tick")
        NSLog("[Scheduler] tick")
        FileLogger.log("[Scheduler] tick")
        
        Task { @MainActor in
            CaptureState.shared.log("⏱️ Capture tick", type: .info)
        }
        
        // Enumerate displays for capture
        let displays = DisplayEnumerator.enumerateActiveDisplays()
        if displays.isEmpty {
            FileLogger.log("[Scheduler] No displays to capture")
            Task { @MainActor in
                CaptureState.shared.log("⚠️ No displays to capture", type: .warning)
            }
            return
        }
        
        FileLogger.log("[Scheduler] Capturing \(displays.count) display(s)")
        
        // Capture screenshots
        let results = ScreenCaptureService.captureDisplays(displays)
        
        if results.isEmpty {
            FileLogger.log("[Scheduler] ⚠️ No captures succeeded")
            Task { @MainActor in
                CaptureState.shared.log("⚠️ No captures succeeded", type: .warning)
            }
            return
        }
        
        FileLogger.log("[Scheduler] ✓ Captured \(results.count) screenshot(s)")
        
        // Process each captured screenshot
        for result in results {
            processCapture(result)
        }
        
        // Also retry any pending uploads
        processPendingUploads()
    }
    
    // MARK: - Capture Processing
    
    private func processCapture(_ result: ScreenCaptureService.CaptureResult) {
        // Check if image has changed significantly
        if let comparator = imageComparator {
            let changeResult = comparator.hasSignificantChange(
                displayId: result.displayInfo.id,
                newImageData: result.imageData
            )
            
            if !changeResult.hasChanged {
                FileLogger.log("[Scheduler] ⏭️ Skipping display \(result.displayInfo.id) - change (\(String(format: "%.2f", changeResult.changePercent))%) below threshold")
                Task { @MainActor in
                    CaptureState.shared.log("⏭️ Skipping \(result.displayInfo.name) - only \(String(format: "%.1f", changeResult.changePercent))% changed", type: .info)
                    CaptureState.shared.recordSkipped()
                }
                return
            }
            
            FileLogger.log("[Scheduler] ✓ Display \(result.displayInfo.id) changed by \(String(format: "%.2f", changeResult.changePercent))%")
            Task { @MainActor in
                CaptureState.shared.log("📸 \(result.displayInfo.name) changed by \(String(format: "%.1f", changeResult.changePercent))%", type: .success)
            }
        }
        
        // 1. Save locally (PNG format from capture)
        guard let storage = self.storage else {
            FileLogger.log("[Scheduler] ⚠️ Storage not initialized - image not saved")
            Task { @MainActor in
                CaptureState.shared.log("⚠️ Storage not initialized", type: .warning)
            }
            return
        }
        
        do {
            let writeResult = try storage.writeImage(result.imageData, filename: result.filename)
            FileLogger.log("[Scheduler]   → Saved: \(writeResult.filename) (\(result.formattedSize))")
            
            Task { @MainActor in
                CaptureState.shared.log("💾 Saved: \(writeResult.filename) (\(result.formattedSize))", type: .success)
                CaptureState.shared.recordCapture()
                CaptureState.shared.refreshLocalFiles()
            }
            
            // 2. If upload enabled, convert to JPEG and upload
            if self.uploadService != nil, let queue = self.uploadQueue {
                // Convert PNG to JPEG for upload (80% quality per PRD)
                guard let jpegData = convertToJPEG(pngData: result.imageData, quality: 0.8) else {
                    FileLogger.log("[Upload] ✗ Failed to convert to JPEG")
                    return
                }
                
                let spacesKey = SpacesUploadService.generateKey(
                    for: result.timestamp,
                    displayId: result.displayInfo.id
                )
                
                // Enqueue for upload tracking
                queue.enqueue(
                    localPath: writeResult.url.path,
                    spacesKey: spacesKey,
                    capturedAt: result.timestamp,
                    displayId: result.displayInfo.id
                )
                
                Task { @MainActor in
                    CaptureState.shared.log("📤 Uploading: \(spacesKey)", type: .info)
                }
                
                // Upload asynchronously
                Task {
                    await uploadAndQueue(
                        imageData: jpegData,
                        spacesKey: spacesKey,
                        timestamp: result.timestamp
                    )
                }
            }
                
        } catch {
            Log.scheduler.error("Failed to save \(result.filename, privacy: .public): \(error.localizedDescription, privacy: .public)")
            FileLogger.log("[Scheduler]   ✗ Failed to save \(result.filename): \(error.localizedDescription)")
            Task { @MainActor in
                CaptureState.shared.log("✗ Failed to save \(result.filename): \(error.localizedDescription)", type: .error)
            }
        }
    }
    
    /// Uploads image to Spaces and pushes to Valkey queue
    private func uploadAndQueue(imageData: Data, spacesKey: String, timestamp: Date) async {
        guard let uploadService = self.uploadService, let queue = self.uploadQueue else { return }
        
        do {
            // Upload to Spaces
            _ = try await uploadService.upload(imageData: imageData, key: spacesKey)
            
            // Mark as completed in queue
            queue.markCompleted(spacesKey: spacesKey)
            
            Task { @MainActor in
                CaptureState.shared.log("✓ Uploaded: \(spacesKey)", type: .success)
                CaptureState.shared.recordUploadSuccess()
                CaptureState.shared.refreshPendingUploads()
            }
            
            // Push to Valkey if configured
            if let valkeyService = self.valkeyService {
                do {
                    try await valkeyService.pushToQueue(imageKey: spacesKey, timestamp: timestamp)
                    Task { @MainActor in
                        CaptureState.shared.log("✓ Queued for processing: \(spacesKey)", type: .success)
                    }
                } catch {
                    // Log but don't fail - the image is uploaded, just not queued
                    FileLogger.log("[Valkey] ✗ Failed to push to queue (image is uploaded): \(error.localizedDescription)")
                    Task { @MainActor in
                        CaptureState.shared.log("⚠️ Failed to queue (image is uploaded): \(error.localizedDescription)", type: .warning)
                    }
                }
            }
            
        } catch {
            // Mark as failed in queue for retry
            queue.markFailed(spacesKey: spacesKey, error: error.localizedDescription)
            Task { @MainActor in
                CaptureState.shared.log("✗ Upload failed: \(error.localizedDescription)", type: .error)
                CaptureState.shared.recordUploadFailure()
                CaptureState.shared.refreshPendingUploads()
            }
        }
    }
    
    /// Processes pending uploads from the queue
    private func processPendingUploads() {
        guard let queue = self.uploadQueue, self.uploadService != nil else { return }
        
        let pending = queue.getPendingUploads()
        if pending.isEmpty { return }
        
        FileLogger.log("[Queue] Processing \(pending.count) pending upload(s)")
        Task { @MainActor in
            CaptureState.shared.log("🔄 Retrying \(pending.count) pending upload(s)", type: .info)
        }
        
        for upload in pending {
            // Read the local file
            guard let imageData = try? Data(contentsOf: URL(fileURLWithPath: upload.localPath)) else {
                FileLogger.log("[Queue] ✗ Cannot read local file: \(upload.localPath)")
                queue.markFailed(spacesKey: upload.spacesKey, error: "Local file not found")
                continue
            }
            
            // Convert to JPEG if needed (local files are PNG)
            let jpegData: Data
            if upload.localPath.hasSuffix(".png") {
                guard let converted = convertToJPEG(pngData: imageData, quality: 0.8) else {
                    queue.markFailed(spacesKey: upload.spacesKey, error: "JPEG conversion failed")
                    continue
                }
                jpegData = converted
            } else {
                jpegData = imageData
            }
            
            // Capture values for async task
            let spacesKey = upload.spacesKey
            let capturedAt = upload.capturedAt
            
            Task {
                await self.uploadAndQueue(
                    imageData: jpegData,
                    spacesKey: spacesKey,
                    timestamp: capturedAt
                )
            }
        }
    }
    
    /// Converts PNG data to JPEG with specified quality
    private func convertToJPEG(pngData: Data, quality: CGFloat) -> Data? {
        guard let nsImage = NSImage(data: pngData),
              let tiffData = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let jpegData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality]) else {
            return nil
        }
        return jpegData
    }
}
