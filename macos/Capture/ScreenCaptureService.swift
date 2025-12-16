import Foundation
import CoreGraphics
import AppKit
import OSLog
import ScreenCaptureKit

/// Captures screenshots from displays and saves them as PNG files
final class ScreenCaptureService {
    
    /// Result of a screen capture operation
    struct CaptureResult {
        let displayInfo: DisplayInfo
        let imageData: Data
        let timestamp: Date
        let filename: String
        let sizeBytes: Int
        
        var formattedSize: String {
            ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)
        }
    }
    
    /// Captures screenshots from all provided displays
    /// - Parameter displays: Array of DisplayInfo to capture
    /// - Returns: Array of CaptureResult for successful captures
    static func captureDisplays(_ displays: [DisplayInfo]) -> [CaptureResult] {
        let startTime = Date()
        var results: [CaptureResult] = []
        
        guard !displays.isEmpty else {
            Log.capture.warning("No displays provided for capture")
            FileLogger.log("[ScreenCaptureService] ⚠️ No displays provided for capture")
            return []
        }
        
        Log.capture.info("Starting capture of \(displays.count, privacy: .public) display(s)")
        NSLog("[ScreenCaptureService] Starting capture of %d display(s)", displays.count)
        FileLogger.log("[ScreenCaptureService] Starting capture of \(displays.count) display(s)")
        
        for display in displays {
            if let result = captureDisplay(display) {
                results.append(result)
            }
        }
        
        let duration = Date().timeIntervalSince(startTime)
        let totalSize = results.reduce(0) { $0 + $1.sizeBytes }
        
        Log.capture.info("Completed capture: \(results.count, privacy: .public)/\(displays.count, privacy: .public) successful in \(String(format: "%.2f", duration), privacy: .public)s, total size: \(totalSize, privacy: .public) bytes")
        NSLog("[ScreenCaptureService] ✓ Completed capture: %d/%d successful in %.2fs, total size: %d bytes", results.count, displays.count, duration, totalSize)
        FileLogger.log("[ScreenCaptureService] ✓ Completed capture: \(results.count)/\(displays.count) successful in \(String(format: "%.2f", duration))s, total size: \(totalSize) bytes")
        
        return results
    }
    
    /// Captures a screenshot from a single display
    /// - Parameter display: DisplayInfo for the display to capture
    /// - Returns: CaptureResult if successful, nil otherwise
    private static func captureDisplay(_ display: DisplayInfo) -> CaptureResult? {
        let captureStart = Date()
        
        Log.capture.info("Capturing display \(display.id, privacy: .public) (\(display.name, privacy: .public))")
        FileLogger.log("[ScreenCaptureService] Capturing display \(display.id) (\(display.name))")

        // Perform a synchronous pre-flight check for screen capture access.
        // This does NOT trigger a permission prompt.
        let hasPermission = CGPreflightScreenCaptureAccess()

        // Use ScreenCaptureKit for macOS 12.3+ ONLY if permission has already been granted.
        if #available(macOS 12.3, *), hasPermission {
            if let result = captureDisplayWithScreenCaptureKit(display, captureStart: captureStart) {
                return result
            }
            // If SCK fails for a non-permission reason, fall through
            FileLogger.log("[ScreenCaptureService] ScreenCaptureKit capture failed unexpectedly, falling back to legacy")
        }
        
        // Fallback: Use CGDisplayCreateImage (captures desktop only, or if permission is not granted)
        if !hasPermission {
            FileLogger.log("[ScreenCaptureService] No permission, using legacy capture (desktop only). Grant permission and restart for full capture.")
        }
        return captureDisplayLegacy(display, captureStart: captureStart)
    }

    /// Captures a display using the legacy CGDisplayCreateImage method
    private static func captureDisplayLegacy(_ display: DisplayInfo, captureStart: Date) -> CaptureResult? {
        guard let cgImage = CGDisplayCreateImage(display.id) else {
            Log.capture.error("Failed to create image for display \(display.id, privacy: .public)")
            NSLog("[ScreenCaptureService] ✗ Failed to create image for display %d", display.id)
            FileLogger.log("[ScreenCaptureService] ✗ Failed to create image for display \(display.id)")
            return nil
        }
        
        // Convert CGImage to NSBitmapImageRep for PNG encoding
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        
        // Generate PNG data
        guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
            Log.capture.error("Failed to encode PNG for display \(display.id, privacy: .public)")
            NSLog("[ScreenCaptureService] ✗ Failed to encode PNG for display %d", display.id)
            FileLogger.log("[ScreenCaptureService] ✗ Failed to encode PNG for display \(display.id)")
            return nil
        }
        
        // Generate timestamped filename
        let timestamp = Date()
        let filename = generateFilename(for: display, timestamp: timestamp)
        
        let captureTime = Date().timeIntervalSince(captureStart)
        
        Log.capture.info("Captured display \(display.id, privacy: .public) [LEGACY]: \(pngData.count, privacy: .public) bytes in \(String(format: "%.3f", captureTime), privacy: .public)s")
        NSLog("[ScreenCaptureService] ✓ Captured display %d [LEGACY]: %d bytes in %.3fs → %@", display.id, pngData.count, captureTime, filename)
        FileLogger.log("[ScreenCaptureService] ✓ Captured display \(display.id) [LEGACY - desktop only]: \(pngData.count) bytes in \(String(format: "%.3f", captureTime))s → \(filename)")
        
        return CaptureResult(
            displayInfo: display,
            imageData: pngData,
            timestamp: timestamp,
            filename: filename,
            sizeBytes: pngData.count
        )
    }
    
    /// Captures using ScreenCaptureKit - properly captures all windows
    @available(macOS 12.3, *)
    private static func captureDisplayWithScreenCaptureKit(_ display: DisplayInfo, captureStart: Date) -> CaptureResult? {
        let semaphore = DispatchSemaphore(value: 0)
        var capturedImage: CGImage?
        var captureError: Error?
        
        Task {
            do {
                // At this point, we assume permission is granted due to the pre-flight check.
                let content = try await SCShareableContent.current
                
                // Find our display
                guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else {
                    FileLogger.log("[ScreenCaptureKit] Display \(display.id) not found in shareable content")
                    semaphore.signal()
                    return
                }
                
                // Create filter - capture everything on this display
                let filter = SCContentFilter(display: scDisplay, excludingWindows: [])
                
                // Configure for high quality
                let config = SCStreamConfiguration()
                config.width = display.width
                config.height = display.height
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = true
                
                // Capture
                capturedImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                
                FileLogger.log("[ScreenCaptureKit] ✓ Captured \(capturedImage!.width)x\(capturedImage!.height)")
            } catch {
                captureError = error
                FileLogger.log("[ScreenCaptureKit] ✗ Error during capture: \(error.localizedDescription)")
            }
            semaphore.signal()
        }
        
        // Wait for capture (with timeout)
        let result = semaphore.wait(timeout: .now() + 5.0)
        
        if result == .timedOut {
            FileLogger.log("[ScreenCaptureKit] ✗ Timeout waiting for capture")
            return nil
        }
        
        guard let cgImage = capturedImage else {
            if let error = captureError {
                Log.capture.error("ScreenCaptureKit error: \(error.localizedDescription, privacy: .public)")
            }
            return nil
        }
        
        // Convert to PNG
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
            FileLogger.log("[ScreenCaptureKit] ✗ Failed to encode PNG")
            return nil
        }
        
        let timestamp = Date()
        let filename = generateFilename(for: display, timestamp: timestamp)
        let captureTime = Date().timeIntervalSince(captureStart)
        
        Log.capture.info("Captured display \(display.id, privacy: .public) [SCK]: \(pngData.count, privacy: .public) bytes in \(String(format: "%.3f", captureTime), privacy: .public)s")
        FileLogger.log("[ScreenCaptureService] ✓ Captured display \(display.id) [ScreenCaptureKit]: \(pngData.count) bytes in \(String(format: "%.3f", captureTime))s → \(filename)")
        
        return CaptureResult(
            displayInfo: display,
            imageData: pngData,
            timestamp: timestamp,
            filename: filename,
            sizeBytes: pngData.count
        )
    }
    
    /// Generates a timestamped filename for a display capture
    /// Format: YYYYMMDD-HHMMSS-<display-name>.png
    /// Example: 20250102-143022-main.png, 20250102-143022-display-2.png
    private static func generateFilename(for display: DisplayInfo, timestamp: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.timeZone = TimeZone.current
        let timestampStr = formatter.string(from: timestamp)
        
        // Use display name from DisplayInfo (e.g., "main" or "display-123")
        return "\(timestampStr)-\(display.name).png"
    }
    
    /// Generates an ISO8601 timestamp string for metadata
    static func iso8601Timestamp(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

