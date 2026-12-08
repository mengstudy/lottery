// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LotteryCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(name: "LotteryCore", targets: ["LotteryCore"]),
        .library(name: "LotteryDB", targets: ["LotteryDB"]),
        .library(name: "LotteryState", targets: ["LotteryState"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")
    ],
    targets: [
        // 系统 SQLite 的模块映射。Apple 平台自带 libsqlite3；
        // Windows/Linux 需要自行安装 sqlite3 开发包（brew/apt/vcpkg）。
        .systemLibrary(
            name: "CSQLite",
            providers: [
                .brew(["sqlite3"]),
                .apt(["libsqlite3-dev"])
            ]
        ),
        // 纯逻辑层：模型、规则、引擎、AI 提示词与解析、同步解析、状态层。
        // 只依赖 Foundation + swift-crypto，可在 Windows 上编译与测试。
        .target(
            name: "LotteryCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto")
            ]
        ),
        // 数据层：schema、DAO、归档 Store、SQLite 桥接。
        .target(
            name: "LotteryDB",
            dependencies: [
                "LotteryCore",
                "CSQLite"
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "LotteryCoreTests",
            dependencies: ["LotteryCore"]
        ),
        // 状态层：UiState + ViewModel + 仓储实现。依赖数据层，但不接触任何 UI 框架，
        // 因此同样可以在 Windows 上编译与测试。
        .target(
            name: "LotteryState",
            dependencies: [
                "LotteryCore",
                "LotteryDB"
            ]
        ),
        .testTarget(
            name: "LotteryDBTests",
            dependencies: ["LotteryDB", "LotteryCore"]
        ),
        .testTarget(
            name: "LotteryStateTests",
            dependencies: ["LotteryState", "LotteryCore", "LotteryDB"]
        )
    ]
)
