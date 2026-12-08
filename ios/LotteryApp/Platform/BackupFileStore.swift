import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// 备份文件读写（对应 Android 的 `ContentResolver` + `Uri`）。
/// 导出走系统文件选择器（`fileExporter`），导入走 `fileImporter`，业务层只看到 reader/writer 闭包。
enum BackupFileStore {
    static let defaultFileName = "lottery-archive-backup.json"

    static func write(_ json: String, to url: URL) throws {
        try Data(json.utf8).write(to: url, options: .atomic)
    }

    static func read(_ url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        return String(decoding: data, as: UTF8.self)
    }

    /// 导出时间戳文件名：`lottery-archive-backup-20240101-120000.json`。
    static func suggestedFileName(now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "lottery-archive-backup-\(formatter.string(from: now)).json"
    }
}

/// 备份 JSON 的 `FileDocument` 包装，供 `fileExporter` 落盘。
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    static var writableContentTypes: [UTType] { [.json] }

    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        let data = configuration.file.regularFileContents ?? Data()
        text = String(decoding: data, as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
