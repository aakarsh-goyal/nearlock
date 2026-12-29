import CoreBluetooth
import Foundation
import SQLite3

struct FoundDevice: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    var seen: Date
    var named: Bool
}

final class BluetoothMonitor: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var onSample: ((Int, Bool) -> Void)?
    var onDevices: (([FoundDevice]) -> Void)?
    var onState: ((CBManagerState) -> Void)?

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var monitored: UUID?
    private var found: [UUID: FoundDevice] = [:]
    private var names: [UUID: String] = [:]
    private var browsing = false
    private var timer: Timer?
    private var lastActiveRead = Date.distantPast
    private var connectStarted = Date.distantPast
    private var lastPublish = Date.distantPast
    var passive = false { didSet { if passive { drop() }; updateScan() } }

    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main)
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.4
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func monitor(_ id: UUID?) {
        drop(); monitored = id; lastActiveRead = .distantPast; updateScan()
    }

    func browse(_ on: Bool) {
        browsing = on
        if !on { found = [:] }
        updateScan()
    }

    func restartScan() { central?.stopScan(); updateScan() }

    private var activeFresh: Bool { Date().timeIntervalSince(lastActiveRead) < 6 }

    private func updateScan() {
        guard let c = central, c.state == .poweredOn else { return }
        // Scanning costs energy: only while browsing, or when the direct connection is not delivering.
        let needed = browsing || (monitored != nil && (passive || !activeFresh))
        if needed && !c.isScanning {
            c.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        } else if !needed && c.isScanning {
            c.stopScan()
        }
    }

    private func drop() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
    }

    private func poll() {
        defer { updateScan() }
        if browsing { publish(force: true) }
        guard let c = central, c.state == .poweredOn, let id = monitored, !passive else { return }
        if peripheral == nil { peripheral = c.retrievePeripherals(withIdentifiers: [id]).first }
        guard let p = peripheral else { return }
        switch p.state {
        case .connected: p.delegate = self; p.readRSSI()
        case .disconnected: connectStarted = Date(); c.connect(p)
        case .connecting:
            if Date().timeIntervalSince(connectStarted) > 30 { drop() }
        default: break
        }
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state != .poweredOn { peripheral = nil }
        onState?(c.state)
        updateScan()
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi: NSNumber) {
        let value = rssi.intValue
        guard value != 127 else { return }
        if p.identifier == monitored && (passive || !activeFresh) { onSample?(min(value, 0), false) }
        guard browsing, value > -90 || p.identifier == monitored else { return }
        let local = ad[CBAdvertisementDataLocalNameKey] as? String
        let known = names[p.identifier] ?? p.name ?? local ?? DeviceNames.lookup(p.identifier)
        if let known { names[p.identifier] = known }
        found[p.identifier] = FoundDevice(id: p.identifier, name: known ?? "Unnamed device \(p.identifier.uuidString.prefix(4))",
                                          rssi: min(value, 0), seen: Date(), named: known != nil)
        publish(force: false)
    }

    private func publish(force: Bool) {
        guard force || Date().timeIntervalSince(lastPublish) > 1 else { return }
        lastPublish = Date()
        found = found.filter { Date().timeIntervalSince($0.value.seen) < 30 }
        onDevices?(Array(found.values))
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.delegate = self; p.readRSSI()
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        lastActiveRead = .distantPast
        updateScan()
    }

    func peripheral(_ p: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard error == nil, p.identifier == monitored, RSSI.intValue != 127 else { return }
        lastActiveRead = Date()
        onSample?(min(RSSI.intValue, 0), true)
    }
}

/// Friendly names macOS already knows for Bluetooth devices.
enum DeviceNames {
    private static var cache: [UUID: String] = [:]
    private static var databases: [(OpaquePointer, String)] = {
        [("/Library/Bluetooth/com.apple.MobileBluetooth.ledevices.paired.db", "PairedDevices"),
         ("/Library/Bluetooth/com.apple.MobileBluetooth.ledevices.other.db", "OtherDevices")].compactMap { path, table in
            var db: OpaquePointer?
            guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return nil }
            return (db, table)
        }
    }()

    static func lookup(_ id: UUID) -> String? {
        if let hit = cache[id] { return hit }
        for (db, table) in databases {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT Name FROM \(table) WHERE Uuid=?", -1, &statement, nil) == SQLITE_OK else { continue }
            defer { sqlite3_finalize(statement) }
            sqlite3_bind_text(statement, 1, id.uuidString, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            guard sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else { continue }
            let name = String(cString: text).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { cache[id] = name; return name }
        }
        return nil
    }
}
