import CoreBluetooth
import HelperCore

/// Sends a short Bluetooth broadcast every few seconds. The idea, from the Beacon project and not yet
/// proven on these Macs, is that this makes macOS restart its own "I'm nearby" signal.
/// The broadcast carries a generic number: no name, nothing about this Mac.
@MainActor
final class Nudger: NSObject, @preconcurrency CBPeripheralManagerDelegate {
    private static let service = CBUUID(string: "FFF0")
    private var manager: CBPeripheralManager?
    private var loop: Task<Void, Never>?
    private var pulse: Task<Void, Never>?
    private var failed = false
    private let changed: () -> Void

    init(changed: @escaping () -> Void) {
        self.changed = changed
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: .main)
    }

    /// What stops the nudging, in words for the menu. Nil when Bluetooth is ready.
    var problem: String? {
        switch manager?.state {
        case .poweredOn: failed ? "Bluetooth refused the signal" : nil
        case .poweredOff: "Bluetooth is off"
        case .unauthorized: "Bluetooth is not allowed for this app"
        case .unsupported: "This Mac cannot broadcast over Bluetooth"
        default: "Waiting for Bluetooth"
        }
    }

    func run(_ on: Bool) {
        guard on else {
            guard let running = loop else { return }
            running.cancel()
            pulse?.cancel()
            loop = nil
            stop()
            return
        }
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.start()
                try? await Task.sleep(for: .seconds(Rules.nudgeEvery))
            }
        }
    }

    private func start() {
        guard let manager, manager.state == .poweredOn else { return }
        manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.service]])
    }

    private func stop() {
        guard let manager, manager.state == .poweredOn else { return }
        manager.stopAdvertising()
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) { changed() }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if failed != (error != nil) {
            failed = error != nil
            changed()
        }
        // The half second counts from when the signal really started.
        pulse?.cancel()
        pulse = Task {
            try? await Task.sleep(for: .seconds(Rules.nudgeLasts))
            guard !Task.isCancelled else { return }
            stop()
        }
    }
}
