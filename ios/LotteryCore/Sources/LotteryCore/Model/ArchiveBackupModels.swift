import Foundation

/// 档案备份摘要（用于导入前预览核对，明确排除 API Key 与诊断日志）
public struct ArchiveBackupSummary: Equatable {
    public let format: String
    public let backupVersion: Int
    public let dbSchemaVersion: Int
    public let exportedAtEpoch: Int64
    public let predictionCount: Int
    public let collectionBatchCount: Int
    public let aiRunCount: Int
    public let entryCount: Int
    public let excludesCredentials: Bool

    public init(
        format: String,
        backupVersion: Int,
        dbSchemaVersion: Int,
        exportedAtEpoch: Int64,
        predictionCount: Int,
        collectionBatchCount: Int,
        aiRunCount: Int,
        entryCount: Int,
        excludesCredentials: Bool = true
    ) {
        self.format = format
        self.backupVersion = backupVersion
        self.dbSchemaVersion = dbSchemaVersion
        self.exportedAtEpoch = exportedAtEpoch
        self.predictionCount = predictionCount
        self.collectionBatchCount = collectionBatchCount
        self.aiRunCount = aiRunCount
        self.entryCount = entryCount
        self.excludesCredentials = excludesCredentials
    }
}

/// 备份恢复结果统计
public struct ArchiveBackupRestoreResult: Equatable {
    public let predictionCount: Int
    public let collectionBatchCount: Int
    public let aiRunCount: Int
    public let entryCount: Int

    public init(
        predictionCount: Int,
        collectionBatchCount: Int,
        aiRunCount: Int,
        entryCount: Int
    ) {
        self.predictionCount = predictionCount
        self.collectionBatchCount = collectionBatchCount
        self.aiRunCount = aiRunCount
        self.entryCount = entryCount
    }
}
