import Foundation
import AppKit

final class AppActivationService {
    static let shared = AppActivationService()

    private init() {}

    /// Activates the app with the given process identifier.
    func activate(pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        app.activate(options: [])
    }
}
