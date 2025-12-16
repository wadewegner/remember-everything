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
        } catch {
            Log.app.error("Failed to initialize storage: \(error.localizedDescription, privacy: .public)")
            NSLog("[App] ✗ Failed to initialize storage: %@", error.localizedDescription)
            FileLogger.log("[App] ✗ Failed to initialize storage: \(error.localizedDescription)")
            FileLogger.log("[App] → Captures will continue but images will not be saved")
        }
        
        // Initialize upload services if configured
        if config.isUploadEnabled {
            uploadService = SpacesUploadService.fromConfig()
            uploadQueue = UploadQueue()
            FileLogger.log("[App] ✓ Upload to Spaces enabled")
            
            if config.isValkeyConfigured {
                valkeyService = ValkeyService.fromConfig()
                FileLogger.log("[App] ✓ Valkey queue enabled")
            } else {
                FileLogger.log("[App] ⚠️ Valkey not configured - uploads won't be queued for processing")
            }
            
            // Process any pending uploads from previous session
            processPendingUploads()
        } else {
            FileLogger.log("[App] ℹ️ Upload disabled - local storage only")
        }
        
        // Trigger a permission prompt if the app doesn't have access yet.
        CGRequestScreenCaptureAccess()
        
        // Log startup messages
        FileLogger.log("[App] Ready to capture")
        FileLogger.log("[App] NOTE: For full window capture, ensure Screen Recording permission is granted")
        FileLogger.log("[App] → If prompted for permission, grant it in System Settings and then restart the app")

        // Start scheduler
        let interval = config.captureIntervalSeconds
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
        
        // Process each captured screenshot
        for result in results {
            processCapture(result)
        }
        
        // Also retry any pending uploads
        processPendingUploads()
    }
    
    // MARK: - Capture Processing
    
    private func processCapture(_ result: ScreenCaptureService.CaptureResult) {
        // 1. Save locally (PNG format from capture)
        guard let storage = self.storage else {
            FileLogger.log("[Scheduler] ⚠️ Storage not initialized - image not saved")
            return
        }
        
            do {
                let writeResult = try storage.writeImage(result.imageData, filename: result.filename)
                FileLogger.log("[Scheduler]   → Saved: \(writeResult.filename) (\(result.formattedSize))")
                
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
            
            // Push to Valkey if configured
            if let valkeyService = self.valkeyService {
                do {
                    try await valkeyService.pushToQueue(imageKey: spacesKey, timestamp: timestamp)
                } catch {
                    // Log but don't fail - the image is uploaded, just not queued
                    FileLogger.log("[Valkey] ✗ Failed to push to queue (image is uploaded): \(error.localizedDescription)")
                }
            }
            
        } catch {
            // Mark as failed in queue for retry
            queue.markFailed(spacesKey: spacesKey, error: error.localizedDescription)
        }
    }
    
    /// Processes pending uploads from the queue
    private func processPendingUploads() {
        guard let queue = self.uploadQueue, self.uploadService != nil else { return }
        
        let pending = queue.getPendingUploads()
        if pending.isEmpty { return }
        
        FileLogger.log("[Queue] Processing \(pending.count) pending upload(s)")
        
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
