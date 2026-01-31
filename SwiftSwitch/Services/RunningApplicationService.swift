import Foundation
import AppKit

/// Info for an app that has no on-screen windows in our CG list.
struct WindowlessAppInfo {
    let pid: pid_t
    let name: String
}

final class RunningApplicationService {
    static let shared = RunningApplicationService()

    private init() {}

    /// Returns regular apps that have no window in the given set of PIDs (e.g. PIDs from CG window list).
    /// Excludes self and Finder when they have no windows.
    func windowlessApps(excludingPIDsWithWindows pidsWithWindows: Set<pid_t>) -> [WindowlessAppInfo] {
        let selfBundleID = Bundle.main.bundleIdentifier

        return NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy == .regular else { return false }
                guard !pidsWithWindows.contains(app.processIdentifier) else { return false }
                guard app.bundleIdentifier != selfBundleID else { return false }
                if app.bundleIdentifier == "com.apple.finder" { return false }
                return true
            }
            .map { app in
                WindowlessAppInfo(pid: app.processIdentifier, name: app.localizedName ?? "Unknown")
            }
    }
}
