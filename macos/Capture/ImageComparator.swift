import Foundation
import AppKit
import CoreGraphics

/// Compares screenshots to detect significant changes
/// Uses direct pixel comparison on downsampled images to avoid uploading duplicates
final class ImageComparator {
    
    /// Result of image comparison
    struct ComparisonResult {
        let hasChanged: Bool
        let changePercent: Double
    }
    
    /// Stored previous downsampled pixel data for each display
    private var previousPixelData: [UInt32: [UInt8]] = [:]
    
    /// Thread-safe access
    private let lock = NSLock()
    
    /// Threshold percentage for considering an image "changed"
    private let thresholdPercent: Double
    
    /// Size to downsample images for comparison
    /// 256x256 = 65536 pixels
    private let comparisonSize: Int = 256
    
    init(thresholdPercent: Double) {
        self.thresholdPercent = thresholdPercent
        Log.capture.info("ImageComparator initialized with threshold: \(thresholdPercent, privacy: .public)%")
        FileLogger.log("[ImageComparator] Initialized: threshold=\(thresholdPercent)%, size=\(comparisonSize)x\(comparisonSize)")
    }
    
    /// Checks if a new image has changed significantly from the previous one for this display
    func hasSignificantChange(displayId: UInt32, newImageData: Data) -> ComparisonResult {
        FileLogger.log("[ImageComparator] Processing display \(displayId), image data size: \(newImageData.count) bytes")
        
        // Downsample new image to pixel array
        guard let newPixels = downsampleToPixels(imageData: newImageData) else {
            FileLogger.log("[ImageComparator] ERROR: Failed to downsample image for display \(displayId)")
            return ComparisonResult(hasChanged: true, changePercent: 100.0)
        }
        
        FileLogger.log("[ImageComparator] Downsampled to \(newPixels.count) bytes for display \(displayId)")
        
        lock.lock()
        defer { lock.unlock() }
        
        // First time seeing this display - store and return as changed
        guard let previousPixels = previousPixelData[displayId] else {
            previousPixelData[displayId] = newPixels
            FileLogger.log("[ImageComparator] First capture for display \(displayId) - storing baseline (\(newPixels.count) bytes)")
            return ComparisonResult(hasChanged: true, changePercent: 100.0)
        }
        
        // Sanity check: make sure arrays are same size
        guard previousPixels.count == newPixels.count else {
            FileLogger.log("[ImageComparator] ERROR: Pixel array size mismatch! prev=\(previousPixels.count) new=\(newPixels.count)")
            previousPixelData[displayId] = newPixels
            return ComparisonResult(hasChanged: true, changePercent: 100.0)
        }
        
        // Compare pixel arrays using normalized color distance
        let changePercent = calculateNormalizedDifference(pixels1: previousPixels, pixels2: newPixels)
        let hasChanged = changePercent >= thresholdPercent
        
        FileLogger.log("[ImageComparator] Display \(displayId): \(String(format: "%.2f", changePercent))% changed (threshold: \(thresholdPercent)%) -> \(hasChanged ? "UPLOAD" : "SKIP")")
        
        // Only update baseline when we upload - this ensures cumulative changes eventually trigger
        if hasChanged {
            previousPixelData[displayId] = newPixels
            FileLogger.log("[ImageComparator] Updated baseline for display \(displayId)")
        }
        
        return ComparisonResult(hasChanged: hasChanged, changePercent: changePercent)
    }
    
    /// Downsamples image to a pixel array for comparison
    private func downsampleToPixels(imageData: Data) -> [UInt8]? {
        guard let nsImage = NSImage(data: imageData) else {
            FileLogger.log("[ImageComparator] ERROR: Could not create NSImage from data")
            return nil
        }
        
        // Get CGImage - try multiple approaches
        var cgImage: CGImage?
        
        // Method 1: Direct from NSImage
        cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        
        // Method 2: If that fails, try via tiff representation
        if cgImage == nil {
            FileLogger.log("[ImageComparator] Trying alternate CGImage extraction method")
            if let tiffData = nsImage.tiffRepresentation,
               let bitmap = NSBitmapImageRep(data: tiffData) {
                cgImage = bitmap.cgImage
            }
        }
        
        guard let finalCGImage = cgImage else {
            FileLogger.log("[ImageComparator] ERROR: Could not extract CGImage")
            return nil
        }
        
        FileLogger.log("[ImageComparator] Source image: \(finalCGImage.width)x\(finalCGImage.height)")
        
        let size = comparisonSize
        let bytesPerPixel = 4 // RGBA
        let bytesPerRow = size * bytesPerPixel
        let totalBytes = size * size * bytesPerPixel
        
        // Create RGBA context
        guard let context = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            FileLogger.log("[ImageComparator] ERROR: Could not create CGContext")
            return nil
        }
        
        // Fill with a known color first to verify drawing works
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        
        // Draw the image
        context.interpolationQuality = .high
        context.draw(finalCGImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        
        guard let pixelData = context.data else {
            FileLogger.log("[ImageComparator] ERROR: Could not get pixel data from context")
            return nil
        }
        
        // Copy pixel data to array
        let buffer = pixelData.assumingMemoryBound(to: UInt8.self)
        var pixels = [UInt8](repeating: 0, count: totalBytes)
        for i in 0..<totalBytes {
            pixels[i] = buffer[i]
        }
        
        // Log a sample of pixel values to verify we're getting real data
        if pixels.count >= 400 {
            let sample = (0..<5).map { i in
                let offset = (i * 50 + 25) * 256 * 4 + 128 * 4 // Sample from different rows, middle column
                return "(\(pixels[offset]),\(pixels[offset+1]),\(pixels[offset+2]))"
            }.joined(separator: " ")
            FileLogger.log("[ImageComparator] Pixel sample (center column): \(sample)")
        }
        
        return pixels
    }
    
    /// Calculates normalized difference between two images
    /// Returns percentage of total possible color difference (0-100%)
    private func calculateNormalizedDifference(pixels1: [UInt8], pixels2: [UInt8]) -> Double {
        let totalPixels = pixels1.count / 4 // RGBA = 4 bytes per pixel
        
        var totalDiff: Int64 = 0
        var pixelsWithAnyChange = 0
        var pixelsWithSignificantChange = 0
        
        // Maximum possible difference per pixel is 255*3 = 765 (all channels max diff)
        let maxDiffPerPixel: Int64 = 765
        let significantThreshold = 15 // Per-channel threshold for "significant" change
        
        for i in 0..<totalPixels {
            let offset = i * 4
            
            let r1 = Int(pixels1[offset])
            let g1 = Int(pixels1[offset + 1])
            let b1 = Int(pixels1[offset + 2])
            
            let r2 = Int(pixels2[offset])
            let g2 = Int(pixels2[offset + 1])
            let b2 = Int(pixels2[offset + 2])
            
            let rDiff = abs(r1 - r2)
            let gDiff = abs(g1 - g2)
            let bDiff = abs(b1 - b2)
            
            let pixelDiff = rDiff + gDiff + bDiff
            totalDiff += Int64(pixelDiff)
            
            if pixelDiff > 0 {
                pixelsWithAnyChange += 1
            }
            
            if rDiff > significantThreshold || gDiff > significantThreshold || bDiff > significantThreshold {
                pixelsWithSignificantChange += 1
            }
        }
        
        // Calculate percentage based on total color difference
        // Max possible total diff = totalPixels * 765
        let maxTotalDiff = Int64(totalPixels) * maxDiffPerPixel
        let normalizedDiffPercent = Double(totalDiff) / Double(maxTotalDiff) * 100.0
        
        // Also calculate based on significant pixel count
        let significantPercent = Double(pixelsWithSignificantChange) / Double(totalPixels) * 100.0
        
        FileLogger.log("[ImageComparator] Stats: totalDiff=\(totalDiff), anyChange=\(pixelsWithAnyChange)/\(totalPixels), significant=\(pixelsWithSignificantChange)/\(totalPixels)")
        FileLogger.log("[ImageComparator] NormalizedDiff=\(String(format: "%.2f", normalizedDiffPercent))%, SignificantPixels=\(String(format: "%.2f", significantPercent))%")
        
        // Use the HIGHER of the two metrics - this catches both:
        // 1. Many pixels changing by small amounts (gradients, anti-aliasing)
        // 2. Few pixels changing by large amounts (new windows on uniform background)
        // Multiply normalizedDiffPercent by a factor to make it comparable scale
        let adjustedNormalizedDiff = normalizedDiffPercent * 3.0 // Scale up since max is ~33% for full screen change
        
        return max(adjustedNormalizedDiff, significantPercent)
    }
    
    /// Clears stored pixels for a display
    func clearHistory(for displayId: UInt32) {
        lock.lock()
        defer { lock.unlock() }
        previousPixelData.removeValue(forKey: displayId)
        FileLogger.log("[ImageComparator] Cleared history for display \(displayId)")
    }
    
    /// Clears all stored pixel data
    func clearAllHistory() {
        lock.lock()
        defer { lock.unlock() }
        previousPixelData.removeAll()
        FileLogger.log("[ImageComparator] Cleared all history")
    }
}
