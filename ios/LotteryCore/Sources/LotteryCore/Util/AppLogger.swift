import Foundation

/// 核心库日志出口。默认丢弃，App 层通过 `sink` 挂接 os_log，避免库直接写标准输出。
public enum AppLogger {
    public enum Level: String {
        case info = "I"
        case warn = "W"
        case error = "E"
    }

    /// (级别, 标签, 文案)。App 层赋值后即生效。
    public static var sink: ((Level, String, String) -> Void)?

    public static func i(_ tag: String, _ message: String) { emit(.info, tag, message) }

    public static func w(_ tag: String, _ message: String) { emit(.warn, tag, message) }

    public static func e(_ tag: String, _ message: String, _ error: Error? = nil) {
        let detail = error.map { "\(message): \($0.localizedDescription)" } ?? message
        emit(.error, tag, detail)
    }

    private static func emit(_ level: Level, _ tag: String, _ message: String) {
        sink?(level, tag, message)
    }
}
