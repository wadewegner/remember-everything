import Foundation

/// Formats extracted data into structured .txt files per PRD schema
final class TextFormatter {
    
    /// Result of formatting text
    struct FormattedText {
        let content: String
        let filename: String
    }
    
    /// Formats extraction results into a structured .txt file content
    /// - Parameters:
    ///   - llmContext: Context extracted from LLM
    ///   - captureTimestamp: When the screenshot was captured
    ///   - displayId: Display identifier
    ///   - displayName: Display name (e.g., "main")
    ///   - captureIntervalSeconds: Configured capture interval
    ///   - retinaScale: Retina scale factor (1.0, 2.0, etc.)
    /// - Returns: Formatted text content and suggested filename
    static func format(
        llmContext: LlmExtractionService.ExtractionResult,
        ocrText: String,
        captureTimestamp: Date,
        displayId: UInt32,
        displayName: String,
        captureIntervalSeconds: Int,
        retinaScale: CGFloat = 2.0 // Keep as default for now
    ) -> FormattedText {
        var lines: [String] = []
        
        // Generate ISO8601 timestamp
        let iso8601Timestamp = ISO8601DateFormatter().string(from: captureTimestamp)
        
        // MARK: - meta section
        lines.append("=== meta ===")
        lines.append("timestamp_utc: \(iso8601Timestamp)")
        lines.append("capture_interval_seconds: \(captureIntervalSeconds)")
        lines.append("display_ids: \(displayId)")
        lines.append("retina_scale_info: \(retinaScale)x")
        lines.append("")
        
        // MARK: - source section
        lines.append("=== source ===")
        lines.append("app_name: \(llmContext.applicationContext)")
        
        if let windowTitle = llmContext.windowTitle {
            lines.append("window_title: \(windowTitle)")
        } else {
            lines.append("window_title: unknown")
        }
        
        // URL candidates can be parsed from OCR text in the future
        lines.append("url_candidates: none")
        lines.append("")
        
        // MARK: - text section
        lines.append("=== text ===")
        lines.append(ocrText.isEmpty ? "(no text detected)" : ocrText)
        lines.append("")
        
        // MARK: - entities section (optional)
        lines.append("=== entities ===")
        // For MVP, we're not doing entity extraction, so mark as placeholder
        lines.append("names: none")
        lines.append("orgs: none")
        lines.append("emails: none")
        lines.append("")
        
        // MARK: - processing section
        lines.append("=== processing ===")
        lines.append("model_name: \(llmContext.modelName)")
        lines.append("model_version: \(llmContext.modelName)") // Same as name for now
        let durationMs = Int(llmContext.processingDuration * 1000)
        lines.append("extraction_duration_ms: \(durationMs)")
        // OCR confidence estimate is not directly available from Vision framework in this simple integration
        lines.append("ocr_confidence_estimate: unknown")
        lines.append("")
        
        let content = lines.joined(separator: "\n")
        
        // Generate filename matching the image filename format
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.timeZone = TimeZone.current
        let timestampStr = formatter.string(from: captureTimestamp)
        let filename = "\(timestampStr)-\(displayName).txt"
        
        return FormattedText(content: content, filename: filename)
    }
    
    /// Writes formatted text to disk
    /// - Parameters:
    ///   - formattedText: The formatted text to write
    ///   - directory: Directory to write to
    /// - Returns: Full path of written file
    /// - Throws: File system errors
    static func write(_ formattedText: FormattedText, to directory: URL) throws -> URL {
        let fileURL = directory.appendingPathComponent(formattedText.filename)
        
        guard let data = formattedText.content.data(using: .utf8) else {
            throw NSError(
                domain: "TextFormatter",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to encode text as UTF-8"]
            )
        }
        
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}

