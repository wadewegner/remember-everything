import OSLog

enum Log {
    static let app = Logger(subsystem: "com.wadewegner.remembereverything", category: "app")
    static let scheduler = Logger(subsystem: "com.wadewegner.remembereverything", category: "scheduler")
    static let permissions = Logger(subsystem: "com.wadewegner.remembereverything", category: "permissions")
    static let config = Logger(subsystem: "com.wadewegner.remembereverything", category: "config")
    static let capture = Logger(subsystem: "com.wadewegner.remembereverything", category: "capture")
    static let storage = Logger(subsystem: "com.wadewegner.remembereverything", category: "storage")
    static let upload = Logger(subsystem: "com.wadewegner.remembereverything", category: "upload")
    static let valkey = Logger(subsystem: "com.wadewegner.remembereverything", category: "valkey")
    static let queue = Logger(subsystem: "com.wadewegner.remembereverything", category: "queue")
}



