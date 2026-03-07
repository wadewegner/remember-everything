import Foundation

struct SpacesConfig: Codable {
    let endpoint: String?
    let region: String?
    let bucket: String?
    let accessKeyId: String?
    let secretAccessKey: String?
}

struct ValkeyConfig: Codable {
    let host: String?
    let port: Int?
    let password: String?
    let tls: Bool?
    let listName: String?
}

struct UploadConfig: Codable {
    let enabled: Bool?
    let retryInitialDelaySeconds: Int?
    let retryMaxDelaySeconds: Int?
    let retryMaxAttempts: Int?
}

struct Config: Codable {
    let captureIntervalSeconds: Int
    let dataDirectory: String
    let spaces: SpacesConfig
    let valkey: ValkeyConfig?
    let upload: UploadConfig?
    
    /// Percentage threshold for image change detection (0.0-100.0)
    /// Default is 5.0% - images with less than 5% pixel difference are considered duplicates
    private let changeThreshold: Double?
    
    enum CodingKeys: String, CodingKey {
        case captureIntervalSeconds
        case dataDirectory
        case spaces
        case valkey
        case upload
        case changeThreshold = "changeThresholdPercent"
    }

    static let `default` = Config(
        captureIntervalSeconds: 10,
        dataDirectory: ("~/RememberEverything/data" as NSString).expandingTildeInPath,
        spaces: SpacesConfig(endpoint: nil, region: nil, bucket: nil, accessKeyId: nil, secretAccessKey: nil),
        valkey: nil,
        upload: UploadConfig(enabled: true, retryInitialDelaySeconds: 2, retryMaxDelaySeconds: 60, retryMaxAttempts: 5),
        changeThreshold: 5.0
    )
    
    /// Returns the change threshold percent, defaulting to 5.0 if not specified
    var changeThresholdPercent: Double {
        changeThreshold ?? 5.0
    }
    
    /// Whether uploads are enabled (requires both spaces and enabled flag)
    var isUploadEnabled: Bool {
        guard let uploadConfig = upload, uploadConfig.enabled == true else { return false }
        guard let endpoint = spaces.endpoint, !endpoint.isEmpty,
              let bucket = spaces.bucket, !bucket.isEmpty,
              let accessKeyId = spaces.accessKeyId, !accessKeyId.isEmpty,
              let secretAccessKey = spaces.secretAccessKey, !secretAccessKey.isEmpty else {
            return false
        }
        return true
    }
    
    /// Whether Valkey queue is configured
    var isValkeyConfigured: Bool {
        guard let valkeyConfig = valkey,
              let host = valkeyConfig.host, !host.isEmpty,
              let port = valkeyConfig.port, port > 0,
              let password = valkeyConfig.password, !password.isEmpty else {
            return false
        }
        return true
    }
}

enum ConfigLoader {
    private static var searchedPaths: [String] { [
        // 1) Environment override
        ProcessInfo.processInfo.environment["REMEMBER_EVERYTHING_CONFIG"],
        // 2) User Application Support
        (NSSearchPathForDirectoriesInDomains(.applicationSupportDirectory, .userDomainMask, true).first ??
         (("~/Library/Application Support" as NSString).expandingTildeInPath))
            + "/RememberEverything/config.json",
        // 3) Project-local dev location
        Bundle.main.resourcePath.map { $0 + "/config.json" },
    ].compactMap { $0 } }

    static func load() -> Config {
        for path in searchedPaths {
            let expanded = (path as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: expanded) {
                do {
                    let data = try Data(contentsOf: URL(fileURLWithPath: expanded))
                    let cfg = try JSONDecoder().decode(Config.self, from: data)
                    Log.config.info("loaded: \(expanded, privacy: .public)")
                    return cfg
                } catch {
                    Log.config.error("failed to parse \(expanded, privacy: .public): \(String(describing: error), privacy: .public)")
                }
            }
        }
        Log.config.info("using defaults")
        return .default
    }
}

final class AppConfig {
    static let shared = AppConfig()
    private(set) var current: Config

    private init() {
        self.current = ConfigLoader.load()
        ensureDirectories()
    }

    private func ensureDirectories() {
        let path = current.dataDirectory
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        } catch {
            Log.config.error("failed to create data directory \(path, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }
}
