import Foundation
import Crypto

/// 稳定种子与摘要：与 Android 的 `StableSeed` 语义一致（SHA-256），
/// 但只要求在 iOS 内部可复现，不追求与 Android 逐字节一致。
public enum StableSeed {
    /// SHA-256 摘要字节。
    public static func digest(_ text: String) -> [UInt8] {
        Array(SHA256.hash(data: Data(text.utf8)))
    }

    /// 小写十六进制摘要。
    public static func hex(_ text: String) -> String {
        digest(text).map { String(format: "%02x", $0) }.joined()
    }

    /// 取摘要前 8 字节（高位在前）作为有符号 64 位整数种子。
    public static func int64(_ text: String) -> Int64 {
        let bytes = digest(text)
        var value: UInt64 = 0
        for index in 0..<8 where index < bytes.count {
            value = (value << 8) | UInt64(bytes[index])
        }
        return Int64(bitPattern: value)
    }

    /// 摘要前 8 字节（高位在前）作为无符号 64 位整数。
    public static func uint64(_ text: String) -> UInt64 {
        let bytes = digest(text)
        var value: UInt64 = 0
        for index in 0..<8 where index < bytes.count {
            value = (value << 8) | UInt64(bytes[index])
        }
        return value
    }
}
