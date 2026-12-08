import Foundation
import LotteryCore

/// 运行日志中心（对应 Android `util/AppLogger`）。
/// 核心库通过 `AppLogger.sink` 投递，App 层负责内存环形队列 + 后台串行落盘 + 体积上限。
final class AppLogStore: ObservableObject {
    struct Entry: Identifiable, Equatable {
        let id: Int64
        let timeFormatted: String
        let level: String
        let tag: String
        let message: String
    }

    static let shared = AppLogStore()

    private let maxMemoryLogs = 500
    private let maxFileSize: Int64 = 2 * 1024 * 1024
    private let ioQueue = DispatchQueue(label: "com.lottery.analyzer.log.io")
    private var idCounter: Int64 = 0

    private(set) var fileURL: URL?

    @Published private(set) var entries: [Entry] = []

    private static let shortFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    private init() {}

    /// 初始化日志目录并挂接核心库日志出口。
    func bootstrap() {
        let directory = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Logs", isDirectory: true)
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("app_runtime.log")
            if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attributes[.size] as? Int64,
               size > maxFileSize {
                try? FileManager.default.removeItem(at: url)
            }
            fileURL = url
        }
        AppLogger.sink = { [weak self] level, tag, message in
            self?.record(level: level, tag: tag, message: message)
        }
        AppLogger.i("AppLogger", "=== 日志系统初始化完成，存储路径: \(fileURL?.path ?? "不可用") ===")
    }

    private static func label(_ level: AppLogger.Level) -> String {
        switch level {
        case .info: return "INFO"
        case .warn: return "WARN"
        case .error: return "ERROR"
        }
    }

    private func record(level: AppLogger.Level, tag: String, message: String) {
        let safeMessage = message.utf16.count > 16384
            ? message.takeText(16384) + "…[日志已截断]"
            : message
        let now = Date()
        let fullTime = Self.fullFormatter.string(from: now)
        let shortTime = Self.shortFormatter.string(from: now)
        let levelLabel = Self.label(level)
        ioQueue.async { [weak self] in
            self?.appendToFile("[\(fullTime)] [\(levelLabel)] [\(tag)]: \(safeMessage)\n")
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.idCounter += 1
            let entry = Entry(
                id: self.idCounter,
                timeFormatted: shortTime,
                level: levelLabel,
                tag: tag,
                message: safeMessage
            )
            if self.entries.count >= self.maxMemoryLogs {
                self.entries.removeFirst()
            }
            self.entries.append(entry)
        }
    }

    private func appendToFile(_ content: String) {
        guard let fileURL else { return }
        let manager = FileManager.default
        if let attributes = try? manager.attributesOfItem(atPath: fileURL.path),
           let size = attributes[.size] as? Int64,
           size > maxFileSize {
            try? Data().write(to: fileURL)
        }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(content.utf8))
        } else {
            try? Data(content.utf8).write(to: fileURL)
        }
    }

    /// 清空内存与本地日志（与落盘保序）。
    func clear() {
        entries.removeAll()
        let url = fileURL
        ioQueue.async {
            guard let url else { return }
            try? Data().write(to: url)
        }
        AppLogger.i("AppLogger", "已清空运行日志")
    }

    /// 获取全部日志的格式化纯文本（与 Android `getLogsAsText` 一致）。
    func exportText() -> String {
        var text = "=== 彩票分析助手运行日志 ===\n"
        text += "导出时间: \(Self.fullFormatter.string(from: Date()))\n"
        text += "总日志数: \(entries.count)\n"
        text += "----------------------------------------\n"
        for entry in entries {
            text += "[\(entry.timeFormatted)] [\(entry.level)] [\(entry.tag)]: \(entry.message)\n"
        }
        return text
    }

    /// 当前日志文件大小（字节），供日志弹窗展示。
    var fileSizeBytes: Int64 {
        guard let fileURL,
              let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attributes[.size] as? Int64 else { return 0 }
        return size
    }
}
