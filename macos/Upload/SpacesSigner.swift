import Foundation
import CommonCrypto

/// AWS Signature Version 4 implementation for DigitalOcean Spaces
/// Spaces uses S3-compatible API which requires AWS Sig V4 authentication
final class SpacesSigner {
    
    private let accessKeyId: String
    private let secretAccessKey: String
    private let region: String
    private let service: String = "s3"
    
    init(accessKeyId: String, secretAccessKey: String, region: String) {
        self.accessKeyId = accessKeyId
        self.secretAccessKey = secretAccessKey
        self.region = region
    }
    
    /// Signs an HTTP request using AWS Signature Version 4
    /// - Parameters:
    ///   - request: The URLRequest to sign (will be modified in place)
    ///   - date: The date to use for signing (defaults to now)
    /// - Returns: The signed request with Authorization header
    func sign(_ request: inout URLRequest, body: Data? = nil, date: Date = Date()) {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        dateFormatter.timeZone = TimeZone(identifier: "UTC")
        let amzDate = dateFormatter.string(from: date)
        
        dateFormatter.dateFormat = "yyyyMMdd"
        let dateStamp = dateFormatter.string(from: date)
        
        // Set required headers
        request.setValue(amzDate, forHTTPHeaderField: "x-amz-date")
        
        // Get host from URL
        guard let host = request.url?.host else { return }
        request.setValue(host, forHTTPHeaderField: "Host")
        
        // Content hash (empty for GET, SHA256 of body for PUT)
        let payloadHash: String
        if let body = body {
            payloadHash = sha256Hex(body)
            request.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")
            request.setValue("\(body.count)", forHTTPHeaderField: "Content-Length")
        } else {
            payloadHash = sha256Hex(Data())
            request.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")
        }
        
        // Create canonical request
        let httpMethod = request.httpMethod ?? "GET"
        let canonicalUri = request.url?.path.isEmpty == true ? "/" : (request.url?.path ?? "/")
        let canonicalQueryString = buildCanonicalQueryString(from: request.url)
        
        // Build signed headers (sorted, lowercase)
        let signedHeadersList = request.allHTTPHeaderFields?
            .keys
            .map { $0.lowercased() }
            .sorted() ?? []
        let signedHeaders = signedHeadersList.joined(separator: ";")
        
        // Build canonical headers
        var canonicalHeaders = ""
        for header in signedHeadersList {
            let value = request.value(forHTTPHeaderField: header) ?? ""
            canonicalHeaders += "\(header):\(value.trimmingCharacters(in: .whitespaces))\n"
        }
        
        let canonicalRequest = [
            httpMethod,
            canonicalUri,
            canonicalQueryString,
            canonicalHeaders,
            signedHeaders,
            payloadHash
        ].joined(separator: "\n")
        
        // Create string to sign
        let algorithm = "AWS4-HMAC-SHA256"
        let credentialScope = "\(dateStamp)/\(region)/\(service)/aws4_request"
        let stringToSign = [
            algorithm,
            amzDate,
            credentialScope,
            sha256Hex(canonicalRequest.data(using: .utf8)!)
        ].joined(separator: "\n")
        
        // Calculate signature
        let signingKey = getSignatureKey(dateStamp: dateStamp)
        let signature = hmacSha256Hex(key: signingKey, data: stringToSign.data(using: .utf8)!)
        
        // Build Authorization header
        let authorizationHeader = "\(algorithm) Credential=\(accessKeyId)/\(credentialScope), SignedHeaders=\(signedHeaders), Signature=\(signature)"
        request.setValue(authorizationHeader, forHTTPHeaderField: "Authorization")
    }
    
    // MARK: - Query String Helpers
    
    /// Build canonical query string with sorted, URL-encoded parameters
    private func buildCanonicalQueryString(from url: URL?) -> String {
        guard let url = url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems, !queryItems.isEmpty else {
            return ""
        }
        
        // Sort query items by name, then by value
        let sortedItems = queryItems.sorted { 
            if $0.name == $1.name {
                return ($0.value ?? "") < ($1.value ?? "")
            }
            return $0.name < $1.name
        }
        
        // URL encode each parameter (AWS requires specific encoding)
        let encodedPairs = sortedItems.map { item -> String in
            let encodedName = awsURLEncode(item.name)
            let encodedValue = awsURLEncode(item.value ?? "")
            return "\(encodedName)=\(encodedValue)"
        }
        
        return encodedPairs.joined(separator: "&")
    }
    
    /// AWS-compatible URL encoding (encodes more characters than standard)
    private func awsURLEncode(_ string: String) -> String {
        // AWS requires encoding all characters except: A-Z, a-z, 0-9, '-', '.', '_', '~'
        var allowedCharacters = CharacterSet.alphanumerics
        allowedCharacters.insert(charactersIn: "-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowedCharacters) ?? string
    }
    
    // MARK: - Crypto Helpers
    
    private func getSignatureKey(dateStamp: String) -> Data {
        let kDate = hmacSha256(key: "AWS4\(secretAccessKey)".data(using: .utf8)!, data: dateStamp.data(using: .utf8)!)
        let kRegion = hmacSha256(key: kDate, data: region.data(using: .utf8)!)
        let kService = hmacSha256(key: kRegion, data: service.data(using: .utf8)!)
        let kSigning = hmacSha256(key: kService, data: "aws4_request".data(using: .utf8)!)
        return kSigning
    }
    
    private func hmacSha256(key: Data, data: Data) -> Data {
        var hmac = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        key.withUnsafeBytes { keyPtr in
            data.withUnsafeBytes { dataPtr in
                CCHmac(CCHmacAlgorithm(kCCHmacAlgSHA256),
                       keyPtr.baseAddress, key.count,
                       dataPtr.baseAddress, data.count,
                       &hmac)
            }
        }
        return Data(hmac)
    }
    
    private func hmacSha256Hex(key: Data, data: Data) -> String {
        let hmacData = hmacSha256(key: key, data: data)
        return hmacData.map { String(format: "%02x", $0) }.joined()
    }
    
    private func sha256Hex(_ data: Data) -> String {
        var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { ptr in
            _ = CC_SHA256(ptr.baseAddress, CC_LONG(data.count), &hash)
        }
        return hash.map { String(format: "%02x", $0) }.joined()
    }
}

