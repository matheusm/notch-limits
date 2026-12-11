import Foundation

extension ProcessInfo.ThermalState {
    var statusLabel: String {
        switch self {
        case .nominal: return tr("Normal", "Normal", "Normal")
        case .fair: return tr("Fair", "Moderado", "Moderado")
        case .serious: return tr("Serious", "Alto", "Alto")
        case .critical: return tr("Critical", "Crítico", "Crítico")
        @unknown default: return tr("Unavailable", "Indisponível", "No disponible")
        }
    }
}

extension SystemBattery.Health {
    var statusLabel: String {
        switch self {
        case .good: return tr("Good", "Boa", "Buena")
        case .fair: return tr("Fair", "Regular", "Regular")
        case .poor: return tr("Poor", "Ruim", "Mala")
        case .service: return tr("Service indicated", "Manutenção indicada", "Se recomienda servicio")
        }
    }
}

extension SystemPower.Source {
    var statusLabel: String {
        switch self {
        case .adapter: return tr("External power", "Energia externa", "Alimentación externa")
        case .battery: return tr("Battery", "Bateria", "Batería")
        case .ups: return tr("UPS", "Nobreak", "SAI")
        }
    }
}

extension SystemStatus.Connection {
    var statusLabel: String {
        switch self {
        case .available: return tr("Available", "Disponível", "Disponible")
        case .connectionRequired: return tr("Connection required", "Conexão necessária", "Requiere conexión")
        case .unavailable: return tr("Unavailable", "Indisponível", "No disponible")
        }
    }
}

extension SystemNetworkInterface.Kind {
    var statusLabel: String {
        switch self {
        case .wifi: return "Wi-Fi"
        case .ethernet: return "Ethernet"
        case .cellular: return tr("Cellular", "Rede móvel", "Red móvil")
        }
    }
}
