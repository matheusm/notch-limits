import Foundation

enum WorkstationConversion: String, CaseIterable {
    case distance, length, temperature, mass, volume, speed

    var title: String {
        switch self {
        case .distance: tr("Distance", "Distância", "Distancia")
        case .length: tr("Length", "Comprimento", "Longitud")
        case .temperature: tr("Temperature", "Temperatura", "Temperatura")
        case .mass: tr("Mass", "Massa", "Masa")
        case .volume: tr("Volume", "Volume", "Volumen")
        case .speed: tr("Speed", "Velocidade", "Velocidad")
        }
    }

    private var units: (Dimension, Dimension) {
        switch self {
        case .distance: (UnitLength.kilometers, UnitLength.miles)
        case .length: (UnitLength.centimeters, UnitLength.inches)
        case .temperature: (UnitTemperature.celsius, UnitTemperature.fahrenheit)
        case .mass: (UnitMass.kilograms, UnitMass.pounds)
        case .volume: (UnitVolume.liters, UnitVolume.gallons)
        case .speed: (UnitSpeed.kilometersPerHour, UnitSpeed.milesPerHour)
        }
    }

    func symbols(reversed: Bool) -> (from: String, to: String) {
        let (from, to) = units
        let liters = tr("US gal", "gal EUA", "gal EE. UU.")
        let target = self == .volume ? liters : to.symbol
        return reversed ? (target, from.symbol) : (from.symbol, target)
    }

    func convert(_ input: String, reversed: Bool, locale: Locale) -> Double? {
        let scanner = Scanner(string: input)
        scanner.locale = locale
        guard let value = scanner.scanDouble(), scanner.isAtEnd, value.isFinite else { return nil }
        let (from, to) = units
        let result = Measurement(value: value, unit: reversed ? to : from).converted(to: reversed ? from : to).value
        return result.isFinite ? result : nil
    }
}
