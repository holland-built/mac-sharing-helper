import CoreBluetooth
import HelperCore

/// Sends a short Bluetooth broadcast every few seconds. The idea, from the Beacon project and not yet
/// proven on these Macs, is that this makes macOS restart its own "I'm nearby" signal.
/// The broadcast carries a generic number: no name, nothing about this Mac.
@MainActor
final class Nudger: NSObject, @preconcurrency CBPeripheralManagerDelegate, @preconcurrency CBCentralManagerDelegate {
    private static let service = CBUUID(string: "FFF0")
    private static let screen = CBUUID(string: "99DA1DC5-8508-47F4-AF15-7DA013793638")
    private var central: CBCentralManager?
    private var duration: TimeInterval?
    private let onSignal: () -> Void
    private var manager: CBPeripheralManager?
    private var loop: Task<Void, Never>?
    private var pulse: Task<Void, Never>?
    private var failed = false
    private let changed: () -> Void

    init(changed: @escaping () -> Void, onSignal: @escaping () -> Void) {
        self.onSignal = onSignal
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
            loop = nil
            stop()
            return
        }
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.start(Self.service, for: Rules.nudgeLasts)
                try? await Task.sleep(for: .seconds(Rules.nudgeEvery))
            }
        }
    }

    var ready: Bool { manager?.state == .poweredOn && duration == nil }

    func signal() { start(Self.screen, for: 5) }

    private func start(_ service: CBUUID, for seconds: TimeInterval) {
        guard ready else { return }
        duration = seconds
        manager?.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [service]])
    }

    private func stop() {
        pulse?.cancel()
        duration = nil
        guard let manager, manager.state == .poweredOn else { return }
        manager.stopAdvertising()
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if peripheral.state != .poweredOn { stop() }
        changed()
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if failed != (error != nil) {
            failed = error != nil
            changed()
        }
        guard let duration else { return }
        // Count from when the signal really started.
        pulse?.cancel()
        pulse = Task {
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            stop()
            // A screen signal may be waiting for the nudge to finish.
            changed()
        }
    }

    func listen(_ on: Bool) {
        if on, central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        guard let central, central.state == .poweredOn, central.isScanning != on else { return }
        if on { central.scanForPeripherals(withServices: [Self.screen]) }
        else { central.stopScan() }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) { changed() }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if central.isScanning { onSignal() }
    }
}
