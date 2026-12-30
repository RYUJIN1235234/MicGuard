// swift-tools-version: 6.2
// 전체 Xcode 없이도 `swift build` / `swift test`로 검사하기 위한 설정.
// 배포용 앱은 MicGuard.xcodeproj로 만든다. 컴파일 설정은 Xcode 쪽과 맞춰 둔다.
import PackageDescription

let settings: [SwiftSetting] = [
    .swiftLanguageMode(.v5),
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "MicGuard",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MicGuard",
            path: "MicGuard",
            exclude: ["Assets.xcassets", "Info.plist", "MicGuard-Bridging-Header.h"],
            swiftSettings: settings),
        .testTarget(
            name: "MicGuardTests",
            dependencies: ["MicGuard"],
            path: "MicGuardTests",
            swiftSettings: settings),
    ]
)
