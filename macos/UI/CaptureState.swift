import Foundation
import SwiftUI
import Combine

/// Activity log entry for the dashboard
struct ActivityLogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let message: String
    let type: LogType
    
    enum LogType {
        case info
        case success
        case warning
        case error
    }
    
    var icon: String {
        switch type {
        case .info: return "info.circle"
        case .success: return "checkmark.circle"
        case .warning: return "exclamationmark.triangle"
        case .error: return "xmark.circle"
        }
    }
    
    var color: Color {
        switch type {
        case .info: return .blue
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}

/// Stats for the dashboard
struct CaptureStats {
    var totalCaptures: Int = 0
    var capturesSkipped: Int = 0
    var uploadsCompleted: Int = 0
    var uploadsFailed: Int = 0
    var lastCaptureTime: Date?
    var sessionStartTime: Date?
}

/// Shared state for the capture service
@MainActor
final class CaptureState: ObservableObject {
    static let shared = CaptureState()
    
    // MARK: - Published State
    @Published var isRunning: Bool = false
    @Published var activityLog: [ActivityLogEntry] = []
    @Published var stats: CaptureStats = CaptureStats()
    @Published var localFiles: [LocalFileInfo] = []
    @Published var pendingUploads: [PendingUploadInfo] = []
    @Published var config: Config = .default
    
    // MARK: - File Info Types
    struct LocalFileInfo: Identifiable, Hashable, Equatable {
        let id: String
        let filename: String
        let path: String
        let size: Int64
        let createdAt: Date
        
        init(filename: String, path: String, size: Int64, createdAt: Date) {
            self.id = path // Use path as unique identifier
            self.filename = filename
            self.path = path
            self.size = size
            self.createdAt = createdAt
        }
        
        var formattedSize: String {
            ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
        
        func hash(into hasher: inout Hasher) {
            hasher.combine(path)
        }
        
        static func == (lhs: LocalFileInfo, rhs: LocalFileInfo) -> Bool {
            lhs.path == rhs.path
        }
    }
    
    struct PendingUploadInfo: Identifiable, Hashable {
        let id: String
        let spacesKey: String
        let localPath: String
        let attempts: Int
        let lastError: String?
        
        init(spacesKey: String, localPath: String, attempts: Int, lastError: String?) {
            self.id = spacesKey
            self.spacesKey = spacesKey
            self.localPath = localPath
            self.attempts = attempts
            self.lastError = lastError
        }
    }
    
    private var refreshTimer: Timer?
    
    private init() {
        config = AppConfig.shared.current
    }
    
    // MARK: - Logging
    
    func log(_ message: String, type: ActivityLogEntry.LogType = .info) {
        let entry = ActivityLogEntry(timestamp: Date(), message: message, type: type)
        activityLog.insert(entry, at: 0)
        
        // Keep only last 100 entries
        if activityLog.count > 100 {
            activityLog = Array(activityLog.prefix(100))
        }
        
        // Also log to file
        FileLogger.log(message)
    }
    
    // MARK: - Stats Updates
    
    func recordCapture() {
        stats.totalCaptures += 1
        stats.lastCaptureTime = Date()
    }
    
    func recordSkipped() {
        stats.capturesSkipped += 1
    }
    
    func recordUploadSuccess() {
        stats.uploadsCompleted += 1
    }
    
    func recordUploadFailure() {
        stats.uploadsFailed += 1
    }
    
    // MARK: - Session Control
    
    func startSession() {
        isRunning = true
        stats.sessionStartTime = Date()
        log("📸 Capture session started", type: .success)
    }
    
    func stopSession() {
        isRunning = false
        log("⏹️ Capture session stopped", type: .info)
    }
    
    // MARK: - File Refresh
    
    func startAutoRefresh() {
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshLocalFiles()
                self?.refreshPendingUploads()
            }
        }
        refreshLocalFiles()
        refreshPendingUploads()
    }
    
    func stopAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }
    
    func refreshLocalFiles() {
        let dataDir = (config.dataDirectory as NSString).expandingTildeInPath
        let fileManager = FileManager.default
        
        guard let contents = try? fileManager.contentsOfDirectory(atPath: dataDir) else {
            localFiles = []
            return
        }
        
        localFiles = contents
            .filter { $0.hasSuffix(".png") }
            .compactMap { filename -> LocalFileInfo? in
                let path = (dataDir as NSString).appendingPathComponent(filename)
                guard let attrs = try? fileManager.attributesOfItem(atPath: path),
                      let size = attrs[.size] as? Int64,
                      let createdAt = attrs[.creationDate] as? Date else {
                    return nil
                }
                return LocalFileInfo(filename: filename, path: path, size: size, createdAt: createdAt)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }
    
    func refreshPendingUploads() {
        let dataDir = (config.dataDirectory as NSString).expandingTildeInPath
        let queuePath = (dataDir as NSString).appendingPathComponent(".pending-uploads.json")
        
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: queuePath)),
              let state = try? JSONDecoder().decode(QueueStateDTO.self, from: data) else {
            pendingUploads = []
            return
        }
        
        pendingUploads = state.pending.map { upload in
            PendingUploadInfo(
                spacesKey: upload.spacesKey,
                localPath: upload.localPath,
                attempts: upload.attempts,
                lastError: upload.lastError
            )
        }
    }
    
    // DTO for reading the queue file
    private struct QueueStateDTO: Codable {
        let pending: [PendingUploadDTO]
    }
    
    private struct PendingUploadDTO: Codable {
        let localPath: String
        let spacesKey: String
        let attempts: Int
        let lastError: String?
    }
}

