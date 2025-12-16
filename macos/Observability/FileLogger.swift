import Foundation

enum FileLogger {
    private static let queue = DispatchQueue(label: "remember.everything.filelogger")

    private static var logURL: URL = {
        let base = (NSSearchPathForDirectoriesInDomains(.applicationSupportDirectory, .userDomainMask, true).first ??
                    ("~/Library/Application Support" as NSString).expandingTildeInPath)
        let dir = URL(fileURLWithPath: base).appendingPathComponent("RememberEverything/logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("debug.log")
    }()

    static func log(_ message: String) {
        queue.async {
            let timestamp = ISO8601DateFormatter().string(from: Date())
            let line = "\(timestamp) \(message)\n"
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: logURL.path) {
                    if let handle = try? FileHandle(forWritingTo: logURL) {
                        defer { try? handle.close() }
                        do { try handle.seekToEnd(); try handle.write(contentsOf: data) } catch { }
                    }
                } else {
                    try? data.write(to: logURL, options: .atomic)
                }
                // Also mirror to /tmp for easy tailing
                let tmpURL = URL(fileURLWithPath: "/tmp/RememberEverything-debug.log")
                if FileManager.default.fileExists(atPath: tmpURL.path) {
                    if let handle = try? FileHandle(forWritingTo: tmpURL) {
                        defer { try? handle.close() }
                        do { try handle.seekToEnd(); try handle.write(contentsOf: data) } catch { }
                    }
                } else {
                    try? data.write(to: tmpURL, options: .atomic)
                }
            }
        }
    }
}


