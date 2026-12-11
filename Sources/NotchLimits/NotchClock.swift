import SwiftUI

enum ClockCity: String, CaseIterable {
    case utc = "Etc/UTC"
    case saoPaulo = "America/Sao_Paulo"
    case newYork = "America/New_York"
    case london = "Europe/London"
    case tokyo = "Asia/Tokyo"

    var zone: TimeZone { TimeZone(identifier: rawValue) ?? .gmt }

    var label: String {
        switch self {
        case .utc: "UTC"
        case .saoPaulo: "São Paulo"
        case .newYork: tr("New York", "Nova York", "Nueva York")
        case .london: tr("London", "Londres", "Londres")
        case .tokyo: tr("Tokyo", "Tóquio", "Tokio")
        }
    }
}

let notchClockKey = "showNotchClock"
let referenceCityKey = "notchClockReferenceCity"
let pinnedClockCitiesKey = "notchClockPinnedCities"

func pinnedClockCities(_ saved: String?, reference: ClockCity) -> [ClockCity] {
    guard let saved else { return [reference] }
    let ids = Set(saved.split(separator: ",").map(String.init))
    return ClockCity.allCases.filter { ids.contains($0.rawValue) }
}

func toggledClockCity(_ city: ClockCity, saved: String?, reference: ClockCity) -> String {
    var cities = Set(pinnedClockCities(saved, reference: reference))
    if cities.remove(city) == nil { cities.insert(city) }
    return ClockCity.allCases.filter(cities.contains).map(\.rawValue).joined(separator: ",")
}

/// O formato de 24 h cabe na orelha mesmo em idiomas que usam AM e PM.
func notchClockTime(_ date: Date, zone: TimeZone = .autoupdatingCurrent, locale: Locale = uiLocale) -> String {
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = zone
    formatter.setLocalizedDateFormatFromTemplate("HHmm")
    return formatter.string(from: date)
}

struct NotchClockSection: View {
    @AppStorage private var city: ClockCity
    @AppStorage private var pinned: String?

    init(defaults: UserDefaults) {
        _city = AppStorage(wrappedValue: .utc, referenceCityKey, store: defaults)
        _pinned = AppStorage(pinnedClockCitiesKey, store: defaults)
    }

    var body: some View {
        Separator()
        TimelineView(.everyMinute) { time in
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 2), spacing: 8) {
                clock(tr("Local time", "Horário local", "Hora local"), time.date, zone: .autoupdatingCurrent)
                ForEach(pinnedClockCities(pinned, reference: city), id: \.self) { option in
                    clock(option.label, time.date, zone: option.zone)
                }
            }
        }
        .padding(.top, 8)
    }

    private func clock(_ label: String, _ date: Date, zone: TimeZone) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).secondaryText()
            Text(notchClockTime(date, zone: zone)).font(Theme.figure)
        }
        .accessibilityElement(children: .combine)
    }
}

struct NotchClockSettings: View {
    @AppStorage private var enabled: Bool
    @AppStorage private var city: ClockCity
    @AppStorage private var pinned: String?

    init(defaults: UserDefaults) {
        _enabled = AppStorage(wrappedValue: false, notchClockKey, store: defaults)
        _city = AppStorage(wrappedValue: .utc, referenceCityKey, store: defaults)
        _pinned = AppStorage(pinnedClockCitiesKey, store: defaults)
    }

    var body: some View {
        HStack(spacing: 6) {
            Chip(tr("Show notch clock", "Mostrar relógio no notch", "Mostrar reloj en el notch"), on: enabled) {
                enabled.toggle()
            }
            if enabled {
                let label = tr("Pinned time zones", "Fusos fixados", "Zonas horarias fijadas")
                let selected = pinnedClockCities(pinned, reference: city)
                Menu {
                    ForEach(ClockCity.allCases, id: \.self) { option in
                        Button {
                            pinned = toggledClockCity(option, saved: pinned, reference: city)
                        } label: {
                            if selected.contains(option) {
                                Label(option.label, systemImage: "checkmark")
                            } else {
                                Text(option.label)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "globe").iconFace()
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(label)
                .accessibilityValue(selected.map(\.label).joined(separator: ", "))
                .help(label)
                if selected.count == 1, let zone = selected.first {
                    Text(zone.label).secondaryText()
                } else {
                    Text(tr("\(selected.count) zones", "\(selected.count) fusos", "\(selected.count) zonas")).secondaryText()
                }
            }
        }
    }
}
