import Foundation

struct SpacesConfig: Codable {
    let endpoint: String?
    let region: String?
    let bucket: String?
    let accessKeyId: String?
    let secretAccessKey: String?
}

struct Config: Codable {
    let captureIntervalSeconds: Int
    let dataDirectory: String
    let spaces: SpacesConfig
    let ollama: OllamaConfig

        static let `default` = Config(
            captureIntervalSeconds: 10,
            dataDirectory: ("~/RememberEverything/data" as NSString).expandingTildeInPath,
            spaces: SpacesConfig(endpoint: nil, region: nil, bucket: nil, accessKeyId: nil, secretAccessKey: nil),
            ollama: OllamaConfig(baseURL: "http://localhost:11434", model: "gemma3:4b")
        )
}

struct OllamaConfig: Codable {
    let baseURL: String
    let model: String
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


