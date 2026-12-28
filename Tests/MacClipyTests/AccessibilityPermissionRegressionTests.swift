import Foundation
import XCTest

final class AccessibilityPermissionRegressionTests: XCTestCase {
    func testAutomaticPasteUsesNonPromptingAccessibilityCheck() throws {
        let source = try swiftSource("Sources/MacClipy/Clipboard/PasteController.swift")
        let pasteFunctionStart = try XCTUnwrap(
            source.range(of: "static func pasteIntoPreviousApplication")
        )
        let resolverStart = try XCTUnwrap(
            source.range(
                of: "static func resolvePasteAttempt",
                range: pasteFunctionStart.upperBound ..< source.endIndex
            )
        )
        let pasteFunction = source[pasteFunctionStart.lowerBound ..< resolverStart.lowerBound]

        XCTAssertTrue(
            pasteFunction.contains(
                "accessibilityTrusted: () -> Bool = { PasteController.isAccessibilityTrusted }"
            )
        )
        XCTAssertFalse(pasteFunction.contains("requestAccessibilityPermission"))
    }

    func testPromptingPermissionRequestIsOnlyWiredToExplicitPermissionActions() throws {
        let pasteSource = try swiftSource("Sources/MacClipy/Clipboard/PasteController.swift")
        let trustCheckStart = try XCTUnwrap(
            pasteSource.range(of: "static var isAccessibilityTrusted")
        )
        let promptRequestStart = try XCTUnwrap(
            pasteSource.range(of: "static func requestAccessibilityPermission")
        )
        let trustCheck = pasteSource[trustCheckStart.lowerBound ..< promptRequestStart.lowerBound]

        XCTAssertTrue(trustCheck.contains("AXIsProcessTrusted()"))
        XCTAssertFalse(trustCheck.contains("AXIsProcessTrustedWithOptions"))

        let appModelSource = try swiftSource("Sources/MacClipy/App/AppModel.swift")
        XCTAssertTrue(
            appModelSource.contains(
                "requestAccessibilityPermission: { PasteController.requestAccessibilityPermission() }"
            )
        )
        XCTAssertEqual(
            try allProductionSwiftSource()
                .components(separatedBy: "PasteController.requestAccessibilityPermission()")
                .count - 1,
            2
        )
    }

    func testLocalBuildIdentityIgnoresProductionOverrides() throws {
        let expected = "jp.techguide.macclipy.development|MacClipy Development"
        XCTAssertEqual(try appIdentity(environment: [:]), expected)
        XCTAssertEqual(
            try appIdentity(environment: [
                "SIGNING_MODE": "adhoc",
                "BUNDLE_ID": "jp.techguide.macclipy",
                "BUNDLE_DISPLAY_NAME": "MacClipy"
            ]),
            expected
        )
    }

    func testDeveloperIDBuildPinsProductionIdentity() throws {
        XCTAssertEqual(
            try appIdentity(environment: [
                "SIGNING_MODE": "developer-id",
                "BUNDLE_ID": "jp.techguide.macclipy.development",
                "BUNDLE_DISPLAY_NAME": "MacClipy Development"
            ]),
            "jp.techguide.macclipy|MacClipy"
        )
    }

    func testAllLocalMakeTargetsPinAdHocSigning() throws {
        let overrides = ["SIGNING_MODE=developer-id", "BUNDLE_ID=jp.techguide.macclipy", "BUNDLE_DISPLAY_NAME=MacClipy"]
        for target in ["build-app", "reapply-local", "run"] {
            let output = try makeDryRun(target: target, arguments: overrides)
            let build = try XCTUnwrap(output.split(separator: "\n").first { $0.hasSuffix("scripts/build-app.sh") })
            let configuration = target == "run" ? "debug" : "release"
            XCTAssertTrue(build.contains("SIGNING_MODE=adhoc BUILD_CONFIG=\"\(configuration)\""), output)
        }
        let check = try makeDryRun(target: "check", arguments: overrides)
        XCTAssertTrue(check.contains("SIGNING_MODE=adhoc scripts/check.sh"))
    }

    func testLocalBuildStopsDistributionAndDevelopmentAppsBeforeLaunching() throws {
        let output = try makeDryRun(
            target: "reapply-local",
            arguments: [
                "DEVELOPMENT_BUNDLE_ID=com.example.overridden-development",
                "DISTRIBUTION_BUNDLE_ID=com.example.overridden-distribution"
            ]
        )

        XCTAssertTrue(
            output.contains(
                "BUNDLE_ID=\"jp.techguide.macclipy\" scripts/app-lifecycle.swift quit-and-wait"
            )
        )
        XCTAssertTrue(
            output.contains(
                "BUNDLE_ID=\"jp.techguide.macclipy.development\" "
                    + "scripts/app-lifecycle.swift quit-and-wait"
            )
        )
        XCTAssertTrue(output.contains("BUNDLE_ID=\"jp.techguide.macclipy.development\" scripts/app-lifecycle.swift wait-running"))
        XCTAssertFalse(output.contains("com.example.overridden"))
    }

    private func appIdentity(environment: [String: String]) throws -> String {
        let command = #"source scripts/app-identity.sh && printf '%s|%s' "$BUNDLE_ID" "$BUNDLE_DISPLAY_NAME""#
        return try runCommand("/bin/bash", arguments: ["-c", command], environment: environment)
    }

    private func makeDryRun(target: String, arguments: [String] = []) throws -> String {
        try runCommand("/usr/bin/make", arguments: ["--dry-run", target] + arguments)
    }

    private func runCommand(_ executable: String, arguments: [String], environment: [String: String]? = nil) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = packageRoot()
        process.standardOutput = output
        process.standardError = output

        try process.run()
        process.waitUntilExit()

        let data = output.fileHandleForReading.readDataToEndOfFile()
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertEqual(process.terminationStatus, 0, text)
        return text
    }

    private func allProductionSwiftSource() throws -> String {
        let sourceRoot = packageRoot().appendingPathComponent("Sources")
        return try FileManager.default
            .subpathsOfDirectory(atPath: sourceRoot.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
            .map { path in
                try String(
                    contentsOf: sourceRoot.appendingPathComponent(path),
                    encoding: .utf8
                )
            }
            .joined(separator: "\n")
    }

    private func swiftSource(_ path: String) throws -> String {
        try String(contentsOf: packageRoot().appendingPathComponent(path), encoding: .utf8)
    }

    private func packageRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
