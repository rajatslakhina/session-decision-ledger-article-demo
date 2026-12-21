// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DecisionLedger",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        // The API this repo versions.
        .library(name: "DecisionLedger", targets: ["DecisionLedger"]),
        // Sample ledger, restatements and handoff notes for the demo app and tests.
        // Demo data: not part of the versioned API, and it can change in any release.
        .library(name: "DecisionLedgerExamples", targets: ["DecisionLedgerExamples"]),
        // Command-line tool for hooks and CI: `ledger digest | check-restatement | lint-handoff`.
        .executable(name: "ledger", targets: ["ledger"])
    ],
    targets: [
        .target(name: "DecisionLedger"),
        .target(name: "DecisionLedgerExamples", dependencies: ["DecisionLedger"]),
        .executableTarget(name: "ledger", dependencies: ["DecisionLedger"]),
        .testTarget(
            name: "DecisionLedgerTests",
            dependencies: ["DecisionLedger", "DecisionLedgerExamples"]
        )
    ]
)
