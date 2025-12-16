import Foundation

/// Service for uploading images to DigitalOcean Spaces
final class SpacesUploadService {
    
    enum UploadError: Error, LocalizedError {
        case notConfigured
        case invalidURL
        case networkError(Error)
        case serverError(statusCode: Int, message: String?)
        case noResponse
        
        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return "Spaces credentials not configured"
            case .invalidURL:
                return "Invalid Spaces endpoint URL"
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            case .serverError(let statusCode, let message):
                return "Server error \(statusCode): \(message ?? "Unknown")"
            case .noResponse:
                return "No response from server"
            }
        }
    }
    
    struct UploadResult {
        let key: String
        let etag: String?
        let uploadDuration: TimeInterval
    }
    
    private let signer: SpacesSigner
    private let endpoint: String
    private let bucket: String
    private let session: URLSession
    
    /// Creates an upload service with credentials from config
    /// Returns nil if Spaces is not properly configured
    static func fromConfig() -> SpacesUploadService? {
        let config = AppConfig.shared.current.spaces
        
        guard let endpoint = config.endpoint, !endpoint.isEmpty,
              let bucket = config.bucket, !bucket.isEmpty,
              let accessKeyId = config.accessKeyId, !accessKeyId.isEmpty,
              let secretAccessKey = config.secretAccessKey, !secretAccessKey.isEmpty,
              let region = config.region, !region.isEmpty else {
            Log.upload.warning("Spaces not fully configured, uploads disabled")
            return nil
        }
        
        let signer = SpacesSigner(
            accessKeyId: accessKeyId,
            secretAccessKey: secretAccessKey,
            region: region
        )
        
        return SpacesUploadService(signer: signer, endpoint: endpoint, bucket: bucket)
    }
    
    init(signer: SpacesSigner, endpoint: String, bucket: String) {
        self.signer = signer
        self.endpoint = endpoint
        self.bucket = bucket
        
        // Configure URLSession with reasonable timeouts
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }
    
    /// Uploads image data to Spaces
    /// - Parameters:
    ///   - imageData: The image data to upload
    ///   - key: The object key (path) in the bucket
    ///   - contentType: MIME type of the image
    /// - Returns: UploadResult on success
    func upload(imageData: Data, key: String, contentType: String = "image/jpeg") async throws -> UploadResult {
        let startTime = Date()
        
        // Build URL: https://bucket.region.digitaloceanspaces.com/key
        // Or: https://region.digitaloceanspaces.com/bucket/key (path style)
        let urlString = "\(endpoint)/\(bucket)/\(key)"
        
        guard let url = URL(string: urlString) else {
            throw UploadError.invalidURL
        }
        
        // Create request
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        
        // Sign the request
        signer.sign(&request, body: imageData)
        
        Log.upload.info("Uploading \(imageData.count, privacy: .public) bytes to \(key, privacy: .public)")
        FileLogger.log("[Upload] Starting upload: \(key) (\(imageData.count) bytes)")
        
        do {
            let (_, response) = try await session.upload(for: request, from: imageData)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw UploadError.noResponse
            }
            
            let duration = Date().timeIntervalSince(startTime)
            
            // Success is 200 or 201
            if httpResponse.statusCode == 200 || httpResponse.statusCode == 201 {
                let etag = httpResponse.value(forHTTPHeaderField: "ETag")
                
                Log.upload.info("✓ Uploaded \(key, privacy: .public) in \(String(format: "%.2f", duration), privacy: .public)s")
                FileLogger.log("[Upload] ✓ Success: \(key) in \(String(format: "%.2f", duration))s")
                
                return UploadResult(key: key, etag: etag, uploadDuration: duration)
            } else {
                Log.upload.error("Upload failed with status \(httpResponse.statusCode, privacy: .public)")
                FileLogger.log("[Upload] ✗ Failed: \(key) - HTTP \(httpResponse.statusCode)")
                throw UploadError.serverError(statusCode: httpResponse.statusCode, message: nil)
            }
        } catch let error as UploadError {
            throw error
        } catch {
            Log.upload.error("Upload network error: \(error.localizedDescription, privacy: .public)")
            FileLogger.log("[Upload] ✗ Network error: \(error.localizedDescription)")
            throw UploadError.networkError(error)
        }
    }
    
    /// Generates the object key for a screenshot
    /// Format: uploads/YYYY/MM/DD/YYYYMMDDTHHMMSSZ-display-N.jpg
    static func generateKey(for timestamp: Date, displayId: UInt32) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        
        // Path components
        formatter.dateFormat = "yyyy"
        let year = formatter.string(from: timestamp)
        formatter.dateFormat = "MM"
        let month = formatter.string(from: timestamp)
        formatter.dateFormat = "dd"
        let day = formatter.string(from: timestamp)
        
        // Filename timestamp
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let fileTimestamp = formatter.string(from: timestamp)
        
        return "uploads/\(year)/\(month)/\(day)/\(fileTimestamp)-display-\(displayId).jpg"
    }
}

