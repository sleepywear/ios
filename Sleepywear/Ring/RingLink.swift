@preconcurrency import CoreBluetooth
import Foundation
import OuraCore
import SleepywearCore

enum RingLinkError: LocalizedError {
    case bluetoothUnavailable(String)
    case timedOut(String)
    case notARing
    case dropped(String)

    var errorDescription: String? {
        switch self {
        case .bluetoothUnavailable(let why): why
        case .timedOut(let stage): "Timed out while \(stage). Keep the ring close, ideally on its charger, and try again."
        case .notARing: "That device didn't look like a ring. Try again with the ring on its charger."
        case .dropped(let why): "The ring disconnected: \(why)"
        }
    }
}

/// One Bluetooth connection to a ring: scan, connect, subscribe, then relay frames.
///
/// The Rust core speaks the ring protocol; this only moves bytes. Outbound frames arrive
/// through `write(data:)` (both cores' writer protocols), inbound notifications leave through `onFrame`. A link is
/// single-use: make a new one for each operation.
///
/// All mutable state is confined to `queue`, which is also the CoreBluetooth queue.
final class RingLink: NSObject, BleWriter, RingWriter, @unchecked Sendable {
    private static let service = CBUUID(string: "98ED0001-A541-11E4-B6A0-0002A5D5C51B")
    private static let writeCharacteristic = CBUUID(string: "98ED0002-A541-11E4-B6A0-0002A5D5C51B")
    /// The Ring 5 charging case advertises an Oura-looking name but is not a ring.
    private static let chargingCaseService = CBUUID(string: "8BC5888F-C577-4F5D-857F-377354093F13")
    /// After the first ring is seen, keep listening this long so the strongest signal wins.
    private static let settle: TimeInterval = 0.8

    /// The ring this iPhone last connected to. iOS won't run an open scan in the background,
    /// but it will reconnect to a peripheral it already knows.
    static var knownRing: UUID? {
        get { UserDefaults.standard.string(forKey: "ring.peripheral").flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "ring.peripheral") }
    }

    private let known: UUID?
    private let queue = DispatchQueue(label: "com.jonathanng.sleepywear.ble")
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var writeTarget: CBCharacteristic?
    private var best: (peripheral: CBPeripheral, rssi: Int)?
    private var awaitingSubscriptions = 0
    private var stage = "starting Bluetooth"
    private var ready: CheckedContinuation<Void, Error>?
    private var onStage: (@Sendable (String) -> Void)?
    private var onFrame: (@Sendable (Data) -> Void)?
    private var onDrop: (@Sendable (String) -> Void)?

    /// With `known`, connects straight to that ring instead of scanning for one.
    init(known: UUID? = nil) {
        self.known = known
        super.init()
    }

    /// Resolves once every notify characteristic is subscribed, so no early reply is missed.
    func connect(
        timeout: TimeInterval = 40,
        onStage: @escaping @Sendable (String) -> Void,
        onFrame: @escaping @Sendable (Data) -> Void,
        onDrop: @escaping @Sendable (String) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                self.ready = continuation
                self.onStage = onStage
                self.onFrame = onFrame
                self.onDrop = onDrop
                self.central = CBCentralManager(delegate: self, queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    guard self.ready != nil else { return }
                    let stage = self.stage
                    self.teardown()
                    self.finish(.failure(RingLinkError.timedOut(stage)))
                }
            }
        }
    }

    func disconnect() {
        queue.async { self.teardown() }
    }

    /// Abandons a connect still in progress; a link already handed to an operation is left alone.
    func cancelConnect() {
        queue.async {
            guard self.ready != nil else { return }
            self.teardown()
            self.finish(.failure(CancellationError()))
        }
    }

    // MARK: BleWriter, RingWriter

    func write(data: Data) {
        queue.async {
            guard let peripheral = self.peripheral, let target = self.writeTarget else { return }
            peripheral.writeValue(data, for: target, type: .withResponse)
        }
    }

    // MARK: Queue-confined helpers

    private func enter(_ stage: String, announce: String) {
        self.stage = stage
        onStage?(announce)
    }

    private func finish(_ result: Result<Void, Error>) {
        guard let ready else { return }
        self.ready = nil
        ready.resume(with: result)
    }

    /// Fails a pending connect, or reports a drop to an operation already under way.
    private func fail(_ error: Error) {
        let wasConnecting = ready != nil
        let onDrop = self.onDrop
        teardown()
        if wasConnecting {
            finish(.failure(error))
        } else {
            onDrop?(error.localizedDescription)
        }
    }

    private func teardown() {
        if let central {
            if central.state == .poweredOn, central.isScanning { central.stopScan() }
            if let peripheral { central.cancelPeripheralConnection(peripheral) }
        }
        peripheral = nil
        writeTarget = nil
        best = nil
        onStage = nil
        onFrame = nil
        onDrop = nil
    }

    private func adopt(_ peripheral: CBPeripheral, via central: CBCentralManager) {
        if central.isScanning { central.stopScan() }
        self.peripheral = peripheral
        peripheral.delegate = self
        enter("connecting to the ring", announce: "Connecting…")
        central.connect(peripheral)
    }
}

extension RingLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            guard peripheral == nil else { return }
            // A ring iOS already holds a link to never shows up in a scan.
            if let held = central.retrieveConnectedPeripherals(withServices: [Self.service]).first {
                return adopt(held, via: central)
            }
            if let known, let ring = central.retrievePeripherals(withIdentifiers: [known]).first {
                return adopt(ring, via: central)
            }
            enter("looking for the ring", announce: "Looking for your ring…")
            // Unfiltered, with duplicates: a worn ring answers scan requests lazily, and its
            // name only travels in that scan response.
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        case .poweredOff:
            fail(RingLinkError.bluetoothUnavailable("Bluetooth is off. Turn it on in Control Centre and try again."))
        case .unauthorized:
            fail(RingLinkError.bluetoothUnavailable("sleepywear isn't allowed to use Bluetooth. Allow it in Settings › Privacy & Security › Bluetooth."))
        case .unsupported:
            fail(RingLinkError.bluetoothUnavailable("This device has no Bluetooth LE."))
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard self.peripheral == nil else { return }
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let name = ((advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "").lowercased()
        guard !services.contains(Self.chargingCaseService), !name.contains("charging case") else { return }
        guard services.contains(Self.service) || name.contains("oura") else { return }

        // 127 is CoreBluetooth's "RSSI unavailable".
        let rssi = RSSI.intValue == 127 ? Int.min : RSSI.intValue
        guard let current = best else {
            best = (peripheral, rssi)
            queue.asyncAfter(deadline: .now() + Self.settle) {
                guard self.peripheral == nil, let winner = self.best?.peripheral, let central = self.central else { return }
                self.adopt(winner, via: central)
            }
            return
        }
        if rssi > current.rssi { best = (peripheral, rssi) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Self.knownRing = peripheral.identifier
        enter("reading the ring's services", announce: "Connecting…")
        peripheral.discoverServices([Self.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        fail(RingLinkError.dropped(error?.localizedDescription ?? "couldn't connect"))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        fail(RingLinkError.dropped(error?.localizedDescription ?? "link closed"))
    }
}

extension RingLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
            return fail(error ?? RingLinkError.notARing)
        }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let characteristics = service.characteristics ?? []
        writeTarget = characteristics.first { $0.uuid == Self.writeCharacteristic }
        let notifying = characteristics.filter { !$0.properties.isDisjoint(with: [.notify, .indicate]) }
        guard writeTarget != nil, !notifying.isEmpty else {
            return fail(error ?? RingLinkError.notARing)
        }
        enter("subscribing to the ring", announce: "Connecting…")
        awaitingSubscriptions = notifying.count
        notifying.forEach { peripheral.setNotifyValue(true, for: $0) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        // A ring that demands an encrypted link refuses the subscription here.
        if let error { return fail(error) }
        awaitingSubscriptions -= 1
        if awaitingSubscriptions <= 0 { finish(.success(())) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let value = characteristic.value else { return }
        onFrame?(value)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { fail(RingLinkError.dropped("write refused (\(error.localizedDescription))")) }
    }
}
