import Foundation
import LotteryCore

/// 应用版本信息（对应 Android 的 `versionName` / `versionCode`）。
enum AppVersionInfo {
    static var current: Pair<String, Int64> {
        let info = Bundle.main.infoDictionary
        let name = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        let codeText = (info?["CFBundleVersion"] as? String) ?? "1"
        return Pair(name, Int64(codeText) ?? 1)
    }

    static var versionName: String { current.first }

    static var versionCode: Int64 { current.second }
}
