// swift-tools-version: 6.0
// ClipAnyKit: one library target per clipAny module (ADR-0002).
// Allowed target dependencies are fixed by the ADR-0002 table and checked in CI
// by scripts/check-module-deps.sh against scripts/allowed-module-deps.json.

import PackageDescription

/// CI builds the package with warnings as errors (ADR-0012 §5). The flag is only
/// applied to our own targets, never to the remote dependencies.
let ourSwiftSettings: [SwiftSetting] = Context.environment["CI"] == "true"
    ? [.unsafeFlags(["-warnings-as-errors"])]
    : []

/// The twelve non-test library targets that make up the `ClipAnyKit` product.
let libraryTargets: [Target] = [
    .target(name: "ClipShared", swiftSettings: ourSwiftSettings),
    .target(name: "ClipSettings", dependencies: ["ClipShared"], swiftSettings: ourSwiftSettings),
    .target(
        name: "ClipSettingsUI",
        dependencies: [
            "ClipShared",
            "ClipSettings",
            "ClipHotkeys",
            .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
        ],
        swiftSettings: ourSwiftSettings
    ),
    .target(
        name: "ClipHistory",
        dependencies: ["ClipShared", .product(name: "GRDB", package: "GRDB.swift")],
        swiftSettings: ourSwiftSettings
    ),
    .target(name: "ClipMonitor", dependencies: ["ClipShared"], swiftSettings: ourSwiftSettings),
    .target(name: "ClipSearch", dependencies: ["ClipShared"], swiftSettings: ourSwiftSettings),
    .target(name: "ClipPermissions", dependencies: ["ClipShared"], swiftSettings: ourSwiftSettings),
    .target(name: "ClipPaster", dependencies: ["ClipShared", "ClipPermissions"], swiftSettings: ourSwiftSettings),
    .target(
        name: "ClipHotkeys",
        dependencies: [
            "ClipShared",
            "ClipSettings",
            .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts"),
        ],
        swiftSettings: ourSwiftSettings
    ),
    .target(
        name: "ClipPopupUI",
        dependencies: ["ClipShared", "ClipSettings", "ClipSearch", "ClipHotkeys"],
        swiftSettings: ourSwiftSettings
    ),
    .target(name: "ClipMenuBar", dependencies: ["ClipShared", "ClipSettings"], swiftSettings: ourSwiftSettings),
    .target(
        name: "ClipUpdates",
        dependencies: ["ClipShared", .product(name: "Sparkle", package: "Sparkle")],
        swiftSettings: ourSwiftSettings
    ),
]

/// Test-only fakes. Not part of any product, so only package test targets can import it.
let testSupportTarget: Target = .target(
    name: "ClipTestSupport",
    dependencies: ["ClipShared"],
    swiftSettings: ourSwiftSettings
)

/// Test-only executables, in no product (only the package's tests run them).
/// `StoreStressHelper` records rapid copies into a temporary store so that
/// `ReliabilityTests` can `SIGKILL` it mid-write (NFR-18, T-081).
let testExecutableTargets: [Target] = [
    .executableTarget(name: "StoreStressHelper", dependencies: ["ClipShared", "ClipHistory"], swiftSettings: ourSwiftSettings),
]

/// Extra test-only dependencies, by test target. ClipMonitorTests drives the real
/// store in its integration tests (architecture §11); the library targets' own
/// dependencies stay as ADR-0002 allows.
let testDependencies: [String: [Target.Dependency]] = [
    "ClipMonitorTests": ["ClipHistory"],
    // PasterTests write through the real PasteboardService onto a FakePasteboard.
    "ClipPasterTests": ["ClipMonitor"],
    // PinsSettingsModelTests edit pins in a real store, reopened from disk (F-29 AC3).
    // The model itself sees only the ClipShared protocols.
    "ClipSettingsUITests": ["ClipHistory"],
    // PreviewEditingTests edit a pin in a real store and write it through the real
    // PasteboardService onto a FakePasteboard (F-29 AC2). ClipPopupUI itself sees
    // only the ClipShared protocols.
    "ClipPopupUITests": ["ClipHistory", "ClipMonitor"],
]

/// Test resources, by test target (copied as-is, read through `Bundle.module`).
let testResources: [String: [Resource]] = [
    "ClipMonitorTests": [.copy("Fixtures")],
]

/// One Swift Testing target per library target: `<Target>Tests`.
let unitTestTargets: [Target] = libraryTargets.map { target in
    .testTarget(
        name: "\(target.name)Tests",
        dependencies: [.target(name: target.name), "ClipTestSupport"] + (testDependencies["\(target.name)Tests"] ?? []),
        resources: testResources["\(target.name)Tests"],
        swiftSettings: ourSwiftSettings
    )
}

/// Package-level XCTest performance tests for search, store and builder.
let perfTestTarget: Target = .testTarget(
    name: "ClipPerfKitTests",
    dependencies: ["ClipShared", "ClipSearch", "ClipHistory", "ClipMonitor", "ClipTestSupport"],
    swiftSettings: ourSwiftSettings
)

let package = Package(
    name: "ClipAnyKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ClipAnyKit", targets: libraryTargets.map(\.name)),
    ],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", .upToNextMajor(from: "2.0.0")),
        .package(url: "https://github.com/sparkle-project/Sparkle", .upToNextMajor(from: "2.6.0")),
        .package(url: "https://github.com/groue/GRDB.swift", .upToNextMajor(from: "7.0.0")),
    ],
    targets: libraryTargets + [testSupportTarget] + testExecutableTargets + unitTestTargets + [perfTestTarget],
    swiftLanguageModes: [.v6]
)
