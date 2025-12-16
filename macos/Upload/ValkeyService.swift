import Foundation
import Network

/// Service for pushing messages to DigitalOcean Managed Valkey
/// Uses raw RESP protocol for minimal dependencies
final class ValkeyService {
    
    enum ValkeyError: Error, LocalizedError {
        case notConfigured
        case connectionFailed(Error)
        case authenticationFailed
        case commandFailed(String)
        case timeout
        case invalidResponse
        
        var errorDescription: String? {
            switch self {
            case .notConfigured:
                return "Valkey not configured"
            case .connectionFailed(let error):
                return "Connection failed: \(error.localizedDescription)"
            case .authenticationFailed:
                return "Authentication failed"
            case .commandFailed(let message):
                return "Command failed: \(message)"
            case .timeout:
                return "Connection timeout"
            case .invalidResponse:
                return "Invalid response from server"
            }
        }
    }
    
    struct QueueMessage: Codable {
        let imageKey: String
        let timestamp: String
        let attempt: Int
        
        enum CodingKeys: String, CodingKey {
            case imageKey = "image_key"
            case timestamp
            case attempt
        }
    }
    
    private let host: String
    private let port: Int
    private let password: String
    private let useTLS: Bool
    private let listName: String
    
    /// Creates a Valkey service from config
    /// Returns nil if Valkey is not properly configured
    static func fromConfig() -> ValkeyService? {
        let config = AppConfig.shared.current.valkey
        
        guard let host = config?.host, !host.isEmpty,
              let port = config?.port, port > 0,
              let password = config?.password, !password.isEmpty else {
            Log.valkey.warning("Valkey not fully configured, queue disabled")
            return nil
        }
        
        let useTLS = config?.tls ?? true
        let listName = config?.listName ?? "images-to-process"
        
        return ValkeyService(host: host, port: port, password: password, useTLS: useTLS, listName: listName)
    }
    
    init(host: String, port: Int, password: String, useTLS: Bool = true, listName: String = "images-to-process") {
        self.host = host
        self.port = port
        self.password = password
        self.useTLS = useTLS
        self.listName = listName
    }
    
    /// Pushes an image key to the processing queue
    /// - Parameters:
    ///   - imageKey: The Spaces object key of the uploaded image
    ///   - timestamp: When the image was captured
    func pushToQueue(imageKey: String, timestamp: Date) async throws {
        let message = QueueMessage(
            imageKey: imageKey,
            timestamp: ISO8601DateFormatter().string(from: timestamp),
            attempt: 1
        )
        
        let encoder = JSONEncoder()
        let jsonData = try encoder.encode(message)
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw ValkeyError.invalidResponse
        }
        
        try await lpush(listName: listName, value: jsonString)
        
        Log.valkey.info("✓ Pushed to queue: \(imageKey, privacy: .public)")
        FileLogger.log("[Valkey] ✓ Pushed to queue: \(imageKey)")
    }
    
    /// Thread-safe completion tracker
    private final class CompletionState: @unchecked Sendable {
        private let lock = NSLock()
        private var _isCompleted = false
        
        var isCompleted: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _isCompleted
        }
        
        /// Atomically checks and sets completed state
        /// Returns true if this call was the one that set it to completed
        func complete() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if _isCompleted { return false }
            _isCompleted = true
            return true
        }
    }
    
    /// Executes LPUSH command
    private func lpush(listName: String, value: String) async throws {
        // Build RESP command: LPUSH listName value
        let command = buildRESPArray(["LPUSH", listName, value])
        let authCommand = buildRESPArray(["AUTH", password])
        
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let hostEndpoint = NWEndpoint.Host(host)
            let portEndpoint = NWEndpoint.Port(rawValue: UInt16(port))!
            
            let parameters: NWParameters = useTLS ? .tls : .tcp
            let connection = NWConnection(host: hostEndpoint, port: portEndpoint, using: parameters)
            
            let completionState = CompletionState()
            
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    // First authenticate
                    connection.send(content: authCommand.data(using: .utf8), completion: .contentProcessed { error in
                        if let error = error {
                            if completionState.complete() {
                                connection.cancel()
                                continuation.resume(throwing: ValkeyError.connectionFailed(error))
                            }
                            return
                        }
                        
                        // Read auth response
                        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { data, _, _, error in
                            if let error = error {
                                if completionState.complete() {
                                    connection.cancel()
                                    continuation.resume(throwing: ValkeyError.connectionFailed(error))
                                }
                                return
                            }
                            
                            guard let data = data, let response = String(data: data, encoding: .utf8) else {
                                if completionState.complete() {
                                    connection.cancel()
                                    continuation.resume(throwing: ValkeyError.invalidResponse)
                                }
                                return
                            }
                            
                            // Check for +OK or error
                            if response.hasPrefix("-") {
                                if completionState.complete() {
                                    connection.cancel()
                                    continuation.resume(throwing: ValkeyError.authenticationFailed)
                                }
                                return
                            }
                            
                            // Now send LPUSH command
                            connection.send(content: command.data(using: .utf8), completion: .contentProcessed { error in
                                if let error = error {
                                    if completionState.complete() {
                                        connection.cancel()
                                        continuation.resume(throwing: ValkeyError.connectionFailed(error))
                                    }
                                    return
                                }
                                
                                // Read LPUSH response
                                connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { data, _, _, error in
                                    defer {
                                        connection.cancel()
                                    }
                                    
                                    guard completionState.complete() else { return }
                                    
                                    if let error = error {
                                        continuation.resume(throwing: ValkeyError.connectionFailed(error))
                                        return
                                    }
                                    
                                    guard let data = data, let response = String(data: data, encoding: .utf8) else {
                                        continuation.resume(throwing: ValkeyError.invalidResponse)
                                        return
                                    }
                                    
                                    // LPUSH returns :N where N is the list length
                                    if response.hasPrefix(":") {
                                        continuation.resume(returning: ())
                                    } else if response.hasPrefix("-") {
                                        let errorMsg = response.trimmingCharacters(in: .whitespacesAndNewlines)
                                        continuation.resume(throwing: ValkeyError.commandFailed(errorMsg))
                                    } else {
                                        continuation.resume(returning: ())
                                    }
                                }
                            })
                        }
                    })
                    
                case .failed(let error):
                    if completionState.complete() {
                        continuation.resume(throwing: ValkeyError.connectionFailed(error))
                    }
                    
                case .cancelled:
                    if completionState.complete() {
                        continuation.resume(throwing: ValkeyError.timeout)
                    }
                    
                default:
                    break
                }
            }
            
            connection.start(queue: .global())
            
            // Timeout after 10 seconds
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                if completionState.complete() {
                    connection.cancel()
                    continuation.resume(throwing: ValkeyError.timeout)
                }
            }
        }
    }
    
    /// Builds a RESP array from command components
    private func buildRESPArray(_ components: [String]) -> String {
        var resp = "*\(components.count)\r\n"
        for component in components {
            resp += "$\(component.utf8.count)\r\n\(component)\r\n"
        }
        return resp
    }
}
