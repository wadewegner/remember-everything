import Foundation

/// Manages pending uploads with retry logic and persistence
/// Survives app restarts by storing state in .pending-uploads.json
final class UploadQueue {
    
    struct PendingUpload: Codable {
        let localPath: String
        let spacesKey: String
        let capturedAt: Date
        let displayId: UInt32
        var attempts: Int
        var lastAttempt: Date?
        var lastError: String?
    }
    
    struct QueueState: Codable {
        let version: Int
        var pending: [PendingUpload]
    }
    
    private var state: QueueState
    private let queueFileURL: URL
    private let queue = DispatchQueue(label: "com.wadewegner.remembereverything.uploadqueue")
    
    private let maxAttempts: Int
    private let initialDelaySeconds: TimeInterval
    private let maxDelaySeconds: TimeInterval
    
    init() {
        // Get queue file path from config directory
        let dataDir = AppConfig.shared.current.dataDirectory
        let expanded = (dataDir as NSString).expandingTildeInPath
        queueFileURL = URL(fileURLWithPath: expanded).appendingPathComponent(".pending-uploads.json")
        
        // Load retry settings from a reasonable default (PRD specifies these)
        maxAttempts = 5
        initialDelaySeconds = 2.0
        maxDelaySeconds = 60.0
        
        // Load existing queue or create empty
        if let data = try? Data(contentsOf: queueFileURL),
           let loadedState = try? JSONDecoder().decode(QueueState.self, from: data) {
            state = loadedState
            Log.queue.info("Loaded \(loadedState.pending.count, privacy: .public) pending uploads from disk")
            FileLogger.log("[Queue] Loaded \(loadedState.pending.count) pending uploads from disk")
        } else {
            state = QueueState(version: 1, pending: [])
            Log.queue.info("Starting with empty upload queue")
        }
    }
    
    /// Adds an upload to the queue
    func enqueue(localPath: String, spacesKey: String, capturedAt: Date, displayId: UInt32) {
        queue.sync {
            let upload = PendingUpload(
                localPath: localPath,
                spacesKey: spacesKey,
                capturedAt: capturedAt,
                displayId: displayId,
                attempts: 0,
                lastAttempt: nil,
                lastError: nil
            )
            state.pending.append(upload)
            saveState()
            Log.queue.info("Enqueued: \(spacesKey, privacy: .public)")
            FileLogger.log("[Queue] Enqueued: \(spacesKey)")
        }
    }
    
    /// Removes a successfully uploaded item from the queue
    func markCompleted(spacesKey: String) {
        queue.sync {
            state.pending.removeAll { $0.spacesKey == spacesKey }
            saveState()
            Log.queue.info("Completed: \(spacesKey, privacy: .public)")
        }
    }
    
    /// Records a failed attempt for an upload
    func markFailed(spacesKey: String, error: String) {
        queue.sync {
            if let index = state.pending.firstIndex(where: { $0.spacesKey == spacesKey }) {
                state.pending[index].attempts += 1
                state.pending[index].lastAttempt = Date()
                state.pending[index].lastError = error
                
                if state.pending[index].attempts >= maxAttempts {
                    Log.queue.error("Giving up on \(spacesKey, privacy: .public) after \(self.maxAttempts, privacy: .public) attempts")
                    FileLogger.log("[Queue] ✗ Giving up on \(spacesKey) after \(maxAttempts) attempts: \(error)")
                    state.pending.remove(at: index)
                } else {
                    FileLogger.log("[Queue] Failed attempt \(state.pending[index].attempts)/\(maxAttempts) for \(spacesKey): \(error)")
                }
                saveState()
            }
        }
    }
    
    /// Gets uploads that are ready to retry
    func getPendingUploads() -> [PendingUpload] {
        return queue.sync {
            let now = Date()
            return state.pending.filter { upload in
                guard let lastAttempt = upload.lastAttempt else {
                    // Never attempted, ready to go
                    return true
                }
                
                // Calculate backoff delay
                let delay = min(
                    initialDelaySeconds * pow(2.0, Double(upload.attempts - 1)),
                    maxDelaySeconds
                )
                
                let readyTime = lastAttempt.addingTimeInterval(delay)
                return now >= readyTime
            }
        }
    }
    
    /// Returns count of pending uploads
    var pendingCount: Int {
        queue.sync { state.pending.count }
    }
    
    private func saveState() {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = .prettyPrinted
            let data = try encoder.encode(state)
            try data.write(to: queueFileURL, options: .atomic)
        } catch {
            Log.queue.error("Failed to save queue state: \(error.localizedDescription, privacy: .public)")
            FileLogger.log("[Queue] ✗ Failed to save state: \(error.localizedDescription)")
        }
    }
}

