// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MoneyIQCore",
    platforms: [
        .iOS(.v26),
        .macOS(.v26)
    ],
    products: [
        .library(name: "MoneyIQCore", targets: ["MoneyIQCore"])
    ],
    targets: [
        .target(
            name: "MoneyIQCore",
            exclude: [
                "Auth", "Backup", "Import", "Intents", "Settings", "Widgets",
                "Insights/BudgetEngine.swift",
                "Insights/InsightsEngine.swift",
                "Insights/LocalFinanceIntelligence.swift",
                "LiveActivity/BudgetLiveActivityManager.swift"
            ]
        ),
        .testTarget(
            name: "MoneyIQCoreTests",
            dependencies: ["MoneyIQCore"],
            exclude: [
                "BackupManagerTests.swift",
                "BudgetEngineTests.swift",
                "InsightsEngineTests.swift",
                "LocalFinanceIntelligenceTests.swift",
                "ReceiptImagePipelineTests.swift",
                "ReceiptParserTests.swift",
                "ShareImportInboxTests.swift",
                "UPIPaymentMessageParserTests.swift",
                "WidgetRouteTests.swift",
                "WidgetSnapshotTests.swift"
            ]
        )
    ]
)
