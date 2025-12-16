import Foundation
import OSLog

final class LlmExtractionService {
    
    enum LlmError: Error {
        case invalidURL
        case imageEncodingFailed
        case networkError(Error)
        case invalidResponse
        case noContent
    }
    
    struct ExtractionResult {
        let applicationContext: String
        let windowTitle: String?
        let processingDuration: TimeInterval
        let modelName: String
    }
    
    static func extractContext(from imageData: Data, completion: @escaping (Result<ExtractionResult, LlmError>) -> Void) {
        let startTime = Date()
        let config = AppConfig.shared.current.ollama
        
        Log.llm.info("Starting LLM context extraction with model: \(config.model, privacy: .public)")
        FileLogger.log("[LLM] Starting context extraction with model: \(config.model)")
        
        // 1. Resize the image for performance
        let resizedData = resize(imageData: imageData, toMaxDimension: 1024)
        FileLogger.log("[LLM] Resized image from \(ByteCountFormatter.string(fromByteCount: Int64(imageData.count), countStyle: .file)) to \(ByteCountFormatter.string(fromByteCount: Int64(resizedData.count), countStyle: .file))")
        
        // 2. Encode resized image to base64
        let base64Image = resizedData.base64EncodedString()
        
        guard let url = URL(string: "\(config.baseURL)/api/generate") else {
            completion(.failure(.invalidURL))
            return
        }
        
        // 3. Craft a simpler, faster prompt
        let prompt = """
        Analyze this screenshot. Identify the primary application in use and the title of the active window.
        Respond in this exact format, with no other text:
        APPLICATION: [application name]
        WINDOW_TITLE: [window title]
        """
        
        let requestBody: [String: Any] = [
            "model": config.model,
            "prompt": prompt,
            "images": [base64Image],
            "stream": false
        ]
        
        guard let jsonData = try? JSONSerialization.data(withJSONObject: requestBody) else {
            FileLogger.log("[LLM] ✗ Failed to serialize request")
            completion(.failure(.imageEncodingFailed))
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData
        request.timeoutInterval = 60.0 // 60 seconds timeout
        
        FileLogger.log("[LLM] Sending request to Ollama...")
        
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            let duration = Date().timeIntervalSince(startTime)
            
            if let error = error {
                Log.llm.error("Network error during LLM extraction: \(error.localizedDescription, privacy: .public)")
                FileLogger.log("[LLM] ✗ Network error: \(error.localizedDescription)")
                completion(.failure(.networkError(error)))
                return
            }
            
            guard let data = data, let responseString = String(data: data, encoding: .utf8) else {
                Log.llm.error("No data or invalid response from Ollama.")
                FileLogger.log("[LLM] ✗ No data or invalid response from Ollama.")
                completion(.failure(.noContent))
                return
            }

            // Temporarily log the full response for debugging
            FileLogger.log("[LLM] Raw Ollama response: \(responseString)")

            do {
                guard let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                      let responseContent = json["response"] as? String else {
                    Log.llm.error("Failed to parse LLM response JSON.")
                    FileLogger.log("[LLM] ✗ Invalid response format")
                    completion(.failure(.invalidResponse))
                    return
                }
                
                // Parse the structured response
                let result = parseStructuredResponse(responseContent, duration: duration, modelName: config.model)
                
                Log.llm.info("✓ LLM extraction completed in \(String(format: "%.2f", duration), privacy: .public)s")
                FileLogger.log("[LLM] ✓ Extraction completed in \(String(format: "%.2f", duration))s")
                FileLogger.log("[LLM]   → Application: \(result.applicationContext)")
                FileLogger.log("[LLM]   → Activity: \(result.windowTitle ?? "Unknown")")
                
                completion(.success(result))
            } catch {
                Log.llm.error("Error parsing LLM response: \(error.localizedDescription, privacy: .public)")
                FileLogger.log("[LLM] ✗ Error parsing LLM response: \(error.localizedDescription)")
                completion(.failure(.invalidResponse))
            }
        }
        
        task.resume()
    }
    
    private static func parseStructuredResponse(_ response: String, duration: TimeInterval, modelName: String) -> ExtractionResult {
        var applicationContext = "Unknown"
        var windowTitle: String? = nil
        
        // Parse the simple key-value response
        let lines = response.components(separatedBy: .newlines)
        
        for line in lines {
            if let value = value(for: "APPLICATION:", in: line) {
                applicationContext = value
            } else if let value = value(for: "WINDOW_TITLE:", in: line) {
                windowTitle = value.isEmpty || value.lowercased() == "unknown" ? nil : value
            }
        }
        
        return ExtractionResult(
            applicationContext: applicationContext,
            windowTitle: windowTitle,
            processingDuration: duration,
            modelName: modelName
        )
    }
    
    /// Helper to extract value from a "KEY: value" string.
    private static func value(for key: String, in line: String) -> String? {
        if line.starts(with: key) {
            return line.replacingOccurrences(of: key, with: "").trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}

// MARK: - Image Resizing Utility
import AppKit

extension LlmExtractionService {
    /// Resizes an image from data to a maximum dimension, preserving aspect ratio.
    /// - Parameters:
    ///   - imageData: The original image data.
    ///   - maxDimension: The maximum width or height for the new image.
    /// - Returns: Resized image data as JPEG (smaller file size), or original data if resizing fails.
    static func resize(imageData: Data, toMaxDimension maxDimension: CGFloat) -> Data {
        guard let nsImage = NSImage(data: imageData) else {
            FileLogger.log("[Resize] Failed to create NSImage from data.")
            return imageData
        }

        let originalSize = nsImage.size
        
        // Check if resize is needed
        if originalSize.width <= maxDimension && originalSize.height <= maxDimension {
            // Still convert to JPEG for smaller size
            if let tiff = nsImage.tiffRepresentation,
               let bitmap = NSBitmapImageRep(data: tiff),
               let jpegData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) {
                return jpegData
            }
            return imageData
        }

        // Calculate new size maintaining aspect ratio
        let aspectRatio = originalSize.width / originalSize.height
        let newSize: NSSize
        if originalSize.width > originalSize.height {
            newSize = NSSize(width: maxDimension, height: maxDimension / aspectRatio)
        } else {
            newSize = NSSize(width: maxDimension * aspectRatio, height: maxDimension)
        }
        
        // Create new image with target size
        let newImage = NSImage(size: newSize)
        newImage.lockFocus()
        
        // Use high quality interpolation
        NSGraphicsContext.current?.imageInterpolation = .high
        
        // Draw the original image scaled to new size
        nsImage.draw(in: NSRect(origin: .zero, size: newSize),
                     from: NSRect(origin: .zero, size: originalSize),
                     operation: .copy,
                     fraction: 1.0)
        
        newImage.unlockFocus()
        
        // Convert to JPEG for smaller file size
        guard let tiff = newImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let jpegData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else {
            FileLogger.log("[Resize] Failed to convert resized image to JPEG.")
            return imageData
        }
        
        FileLogger.log("[Resize] ✓ Resized from \(Int(originalSize.width))x\(Int(originalSize.height)) to \(Int(newSize.width))x\(Int(newSize.height)), \(ByteCountFormatter.string(fromByteCount: Int64(imageData.count), countStyle: .file)) → \(ByteCountFormatter.string(fromByteCount: Int64(jpegData.count), countStyle: .file))")
        
        return jpegData
    }
}

