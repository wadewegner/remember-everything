import Foundation

/// Client for browsing DigitalOcean Spaces (S3-compatible API)
final class SpacesClient {
    
    struct SpacesObject: Identifiable, Hashable {
        let id: String
        let key: String
        let lastModified: Date?
        let size: Int64
        let isFolder: Bool
        
        var filename: String {
            key.components(separatedBy: "/").last ?? key
        }
        
        var formattedSize: String {
            ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
    }
    
    struct ListResult {
        let objects: [SpacesObject]
        let folders: [String]
        let isTruncated: Bool
        let nextMarker: String?
    }
    
    enum SpacesError: Error, LocalizedError {
        case notConfigured
        case invalidURL
        case networkError(Error)
        case parseError(String)
        case serverError(Int, String?)
        
        var errorDescription: String? {
            switch self {
            case .notConfigured: return "Spaces not configured"
            case .invalidURL: return "Invalid URL"
            case .networkError(let e): return "Network error: \(e.localizedDescription)"
            case .parseError(let msg): return "Parse error: \(msg)"
            case .serverError(let code, let msg): return "Server error \(code): \(msg ?? "")"
            }
        }
    }
    
    private let signer: SpacesSigner
    private let endpoint: String
    private let session: URLSession
    
    init(signer: SpacesSigner, endpoint: String) {
        self.signer = signer
        self.endpoint = endpoint
        
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: config)
    }
    
    static func fromConfig() -> SpacesClient? {
        let config = AppConfig.shared.current.spaces
        
        guard let endpoint = config.endpoint, !endpoint.isEmpty,
              let accessKeyId = config.accessKeyId, !accessKeyId.isEmpty,
              let secretAccessKey = config.secretAccessKey, !secretAccessKey.isEmpty,
              let region = config.region, !region.isEmpty else {
            return nil
        }
        
        let signer = SpacesSigner(
            accessKeyId: accessKeyId,
            secretAccessKey: secretAccessKey,
            region: region
        )
        
        return SpacesClient(signer: signer, endpoint: endpoint)
    }
    
    /// Lists objects in a bucket with optional prefix
    func listObjects(bucket: String, prefix: String = "", delimiter: String = "/", maxKeys: Int = 100) async throws -> ListResult {
        var urlComponents = URLComponents(string: "\(endpoint)/\(bucket)")!
        urlComponents.queryItems = [
            URLQueryItem(name: "list-type", value: "2"),
            URLQueryItem(name: "prefix", value: prefix),
            URLQueryItem(name: "delimiter", value: delimiter),
            URLQueryItem(name: "max-keys", value: "\(maxKeys)")
        ]
        
        guard let url = urlComponents.url else {
            throw SpacesError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        
        signer.sign(&request, body: Data())
        
        do {
            let (data, response) = try await session.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw SpacesError.networkError(NSError(domain: "SpacesClient", code: 0))
            }
            
            if httpResponse.statusCode != 200 {
                let body = String(data: data, encoding: .utf8)
                throw SpacesError.serverError(httpResponse.statusCode, body)
            }
            
            return try parseListResponse(data)
        } catch let error as SpacesError {
            throw error
        } catch {
            throw SpacesError.networkError(error)
        }
    }
    
    /// Downloads an object and returns its data
    func downloadObject(bucket: String, key: String) async throws -> Data {
        let urlString = "\(endpoint)/\(bucket)/\(key)"
        
        guard let url = URL(string: urlString) else {
            throw SpacesError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        
        signer.sign(&request, body: Data())
        
        do {
            let (data, response) = try await session.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw SpacesError.networkError(NSError(domain: "SpacesClient", code: 0))
            }
            
            if httpResponse.statusCode != 200 {
                throw SpacesError.serverError(httpResponse.statusCode, nil)
            }
            
            return data
        } catch let error as SpacesError {
            throw error
        } catch {
            throw SpacesError.networkError(error)
        }
    }
    
    /// Parses the S3 ListObjectsV2 XML response
    private func parseListResponse(_ data: Data) throws -> ListResult {
        let parser = S3ListParser(data: data)
        return try parser.parse()
    }
}

/// Simple XML parser for S3 ListObjectsV2 response
private class S3ListParser: NSObject, XMLParserDelegate {
    private let parser: XMLParser
    private var objects: [SpacesClient.SpacesObject] = []
    private var folders: [String] = []
    private var isTruncated = false
    private var nextMarker: String?
    
    private var currentElement = ""
    private var currentKey = ""
    private var currentLastModified: Date?
    private var currentSize: Int64 = 0
    private var currentPrefix = ""
    private var textBuffer = ""
    
    private let dateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    
    init(data: Data) {
        self.parser = XMLParser(data: data)
        super.init()
        parser.delegate = self
    }
    
    func parse() throws -> SpacesClient.ListResult {
        parser.parse()
        return SpacesClient.ListResult(
            objects: objects,
            folders: folders,
            isTruncated: isTruncated,
            nextMarker: nextMarker
        )
    }
    
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        currentElement = elementName
        textBuffer = ""
        
        if elementName == "Contents" {
            currentKey = ""
            currentLastModified = nil
            currentSize = 0
        } else if elementName == "CommonPrefixes" {
            currentPrefix = ""
        }
    }
    
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }
    
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let text = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        
        switch elementName {
        case "Key":
            currentKey = text
        case "LastModified":
            currentLastModified = dateFormatter.date(from: text)
        case "Size":
            currentSize = Int64(text) ?? 0
        case "Prefix":
            if currentElement == "Prefix" || currentElement == "CommonPrefixes" {
                currentPrefix = text
            }
        case "IsTruncated":
            isTruncated = text.lowercased() == "true"
        case "NextContinuationToken":
            nextMarker = text
        case "Contents":
            if !currentKey.isEmpty {
                let obj = SpacesClient.SpacesObject(
                    id: currentKey,
                    key: currentKey,
                    lastModified: currentLastModified,
                    size: currentSize,
                    isFolder: false
                )
                objects.append(obj)
            }
        case "CommonPrefixes":
            if !currentPrefix.isEmpty {
                folders.append(currentPrefix)
            }
        default:
            break
        }
        
        currentElement = ""
    }
}



