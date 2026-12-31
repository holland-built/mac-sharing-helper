import Foundation
import IOKit.ps
import notify

/// Stops this Mac from going to sleep when left alone. The screen can still go dark, and closing the
/// lid, choosing Sleep and locking still work.
@MainActor
final class Awake {
    private var held: NSObjectProtocol?
    private var token: Int32 = 0

    /// `powerChanged` runs when the charger goes in or out.
    init(powerChanged: @escaping @MainActor () -> Void) {
        notify_register_dispatch(kIOPSNotifyPowerSource, &token, .main) { _ in
            MainActor.assumeIsolated { powerChanged() }
        }
    }

    /// Only a clear "on AC" from the battery counts. If macOS cannot say, the answer is no.
    static var pluggedIn: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        return sources.contains {
            let source = IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
            return source?[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        }
    }

    func hold(_ on: Bool) {
        if on, held == nil {
            held = ProcessInfo.processInfo.beginActivity(
                options: .idleSystemSleepDisabled, reason: "Keep This Mac Awake is on")
        } else if !on, let running = held {
            ProcessInfo.processInfo.endActivity(running)
            held = nil
        }
    }
}
