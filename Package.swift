// swift-tools-version: 6.2
// dropbox-run: the parts of the Terminal download route of dropbox-use that bash cannot
// do reliably (MacHelpdesk/mac-dropbox#36). Darwin APIs only; no other packages.
import PackageDescription

let package = Package(
    name: "dropbox-run",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "dropbox-run", targets: ["dropbox-run"]),
    ],
    targets: [
        .target(name: "DropboxRunCore"),
        .executableTarget(name: "dropbox-run", dependencies: ["DropboxRunCore"]),
        // The repo's tests/ folder holds the bash suites; the Swift tests sit beside them.
        .testTarget(name: "DropboxRunCoreTests", dependencies: ["DropboxRunCore"], path: "tests/DropboxRunCoreTests"),
    ]
)
