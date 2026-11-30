//
//  SigningMigration.swift
//  googleCalendarWidget
//

import Foundation
import os
import Security

/// macOS ties privacy permissions (TCC) to an app's code signature. When the signing team changes,
/// the old grants can stop working while still showing as enabled in System Settings. This detects
/// that change on launch and wipes the stale grants once, so macOS asks again under the new signature.
enum SigningMigration {
    private static let teamKey = "signingMigration.lastTeamID"
    private static let logger = Logger(subsystem: "com.hitjack007.calwidget", category: "permissions")

    /// The app and its widget extension each hold their own permissions.
    private static let bundleIDs = [
        "com.hitjack007.calwidget",
        "com.hitjack007.calwidget.widget",
    ]

    /// Call once, early in launch. Resets permissions when the signing team differs from the one
    /// this install last ran under. Fresh installs only record the current team.
    static func runIfNeeded(isFreshInstall: Bool) {
        let current = currentTeamID()
        let stored = UserDefaults.standard.string(forKey: teamKey)
        guard stored != current else { return }

        // Record first so a crash mid-reset can't reset again on the next launch and wipe
        // grants the user has already re-made.
        UserDefaults.standard.set(current, forKey: teamKey)

        if isFreshInstall {
            logger.notice("Signing team recorded for fresh install: \(current)")
            return
        }

        logger.notice("Signing team changed (\(stored ?? "unrecorded") -> \(current)); resetting permissions")
        resetAllPermissions()
    }

    /// Wipes every TCC grant for the app and widget.
    static func resetAllPermissions() {
        for bundleID in bundleIDs {
            let status = runTCCUtil(bundleID: bundleID)
            logger.notice("tccutil reset All \(bundleID): exit \(status)")
        }
    }

    private static func runTCCUtil(bundleID: String) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "All", bundleID]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            logger.error("tccutil failed to launch, \(type(of: error))")
            return -1
        }
    }

    /// The running binary's Team ID, or "none" when ad-hoc signed (local/unsigned builds).
    static func currentTeamID() -> String {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return "none" }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return "none" }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any],
              let team = dict[kSecCodeInfoTeamIdentifier as String] as? String
        else { return "none" }
        return team
    }
}
