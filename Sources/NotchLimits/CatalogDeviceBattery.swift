import CoreBluetooth
import SwiftUI

func catalogBatteryPercent(_ data: Data?) -> Int? {
    guard let data, data.count == 1, let percent = data.first, percent <= 100 else { return nil }
    return Int(percent)
}

struct CatalogBatteryReading: Identifiable {
    let id: UUID
    let name: String
    let percent: Int
}

@MainActor
final class CatalogDeviceBattery: NSObject, ObservableObject, @preconcurrency CBCentralManagerDelegate,
    @preconcurrency CBPeripheralDelegate {
    static let shared = CatalogDeviceBattery()
    private let service = CBUUID(string: "180F")
    private let level = CBUUID(string: "2A19")
    @Published private(set) var readings: [CatalogBatteryReading] = []
    @Published private(set) var message: String?
    @Published private(set) var busy = false
    private var manager: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var timeout: Task<Void, Never>?
    private var started = false

    func read(beforePermission: () -> Void) {
        guard !busy else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else {
            message = tr(
                "Bluetooth access requires the bundled app.",
                "O acesso ao Bluetooth requer o app empacotado.",
                "El acceso a Bluetooth requiere el paquete de la app."
            )
            return
        }
        if CBManager.authorization == .notDetermined { beforePermission() }
        readings = []
        message = nil
        busy = true
        manager = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        // O prazo começa depois da decisão do sistema, que pode ficar aberta.
    }

    func stop() {
        closeConnections()
        readings = []
        message = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard manager === central else { return }
        switch central.state {
        case .poweredOn: readConnected(using: central)
        case .unauthorized:
            closeConnections()
            message = tr("Allow access in System Settings › Privacy & Security › Bluetooth.",
                         "Autorize em Ajustes do Sistema › Privacidade e Segurança › Bluetooth.",
                         "Autoriza en Ajustes del Sistema › Privacidad y seguridad › Bluetooth.")
        case .poweredOff, .unsupported:
            closeConnections()
            message = tr("Bluetooth is unavailable.", "Bluetooth indisponível.", "Bluetooth no está disponible.")
        case .unknown, .resetting: break
        @unknown default: finishReading()
        }
    }

    private func readConnected(using central: CBCentralManager) {
        guard !started else { return }
        started = true
        let devices = central.retrieveConnectedPeripherals(withServices: [service])
        guard !devices.isEmpty else {
            finishReading()
            return
        }
        for peripheral in devices {
            peripherals[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral)
        }
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled { self?.finishReading() }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard manager === central, peripherals[peripheral.identifier] === peripheral else { return }
        peripheral.discoverServices([service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if manager === central { complete(peripheral) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if manager === central { complete(peripheral) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripherals[peripheral.identifier] === peripheral else { return }
        guard error == nil, let battery = peripheral.services?.first(where: { $0.uuid == service }) else {
            complete(peripheral)
            return
        }
        peripheral.discoverCharacteristics([level], for: battery)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripherals[peripheral.identifier] === peripheral else { return }
        let characteristic = service.characteristics?.first { $0.uuid == level && $0.properties.contains(.read) }
        guard error == nil, let battery = characteristic else {
            complete(peripheral)
            return
        }
        peripheral.readValue(for: battery)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripherals[peripheral.identifier] === peripheral, characteristic.uuid == level else { return }
        if error == nil, let percent = catalogBatteryPercent(characteristic.value) {
            let name = peripheral.name ?? tr("Bluetooth device", "Dispositivo Bluetooth", "Dispositivo Bluetooth")
            readings.append(CatalogBatteryReading(id: peripheral.identifier, name: name, percent: percent))
        }
        complete(peripheral)
    }

    private func complete(_ peripheral: CBPeripheral) {
        guard peripherals.removeValue(forKey: peripheral.identifier) != nil else { return }
        peripheral.delegate = nil
        manager?.cancelPeripheralConnection(peripheral)
        if peripherals.isEmpty { finishReading() }
    }

    private func finishReading() {
        closeConnections()
        if readings.isEmpty {
            message = tr("No connected Bluetooth device exposes a readable battery level.",
                         "Nenhum dispositivo Bluetooth conectado oferece um nível de bateria legível.",
                         "Ningún dispositivo Bluetooth conectado ofrece un nivel de batería legible.")
        }
    }

    private func closeConnections() {
        for peripheral in peripherals.values {
            peripheral.delegate = nil
            manager?.cancelPeripheralConnection(peripheral)
        }
        peripherals = [:]
        manager?.delegate = nil
        manager = nil
        started = false
        busy = false
        timeout?.cancel()
        timeout = nil
    }
}
