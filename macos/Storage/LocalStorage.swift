import Foundation

/// Manages local storage of screenshot images
final class LocalStorage {
    
    /// Result of writing an image
    struct WriteResult {
        let filename: String
        let url: URL
        let sizeBytes: Int
    }
    
    /// The directory URL where images are stored
    let directoryURL: URL
    
    /// The path string for logging
    var path: String { directoryURL.path }
    
    /// Initializes local storage with the configured data directory
    /// - Throws: If the directory cannot be created
    init() throws {
        let configPath = AppConfig.shared.current.dataDirectory
        let expandedPath = (configPath as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expandedPath, isDirectory: true)
        
        // Create directory if it doesn't exist
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        
        self.directoryURL = url
        Log.storage.info("Initialized storage at: \(url.path, privacy: .public)")
    }
    
    /// Writes image data to disk
    /// - Parameters:
    ///   - imageData: The raw image data (PNG or JPEG)
    ///   - filename: The filename to use
    /// - Returns: WriteResult with details about the written file
    /// - Throws: File system errors
    func writeImage(_ imageData: Data, filename: String) throws -> WriteResult {
        let fileURL = directoryURL.appendingPathComponent(filename)
        
        try imageData.write(to: fileURL, options: .atomic)
        
        Log.storage.info("Wrote image: \(filename, privacy: .public) (\(imageData.count, privacy: .public) bytes)")
        
        return WriteResult(
            filename: filename,
            url: fileURL,
            sizeBytes: imageData.count
        )
    }
}
