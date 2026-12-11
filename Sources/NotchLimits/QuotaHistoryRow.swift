import SwiftUI

struct QuotaHistoryRow: View {
    let days: [DailyQuotaPeak]

    var body: some View {
        let title = tr("7-day peaks (UTC)", "Picos em 7 dias (UTC)", "Picos en 7 días (UTC)")
        let formatter = DateFormatter()
        formatter.locale = uiLocale
        formatter.timeZone = QuotaHistory.timeZone
        formatter.setLocalizedDateFormatFromTemplate("Md")
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).secondaryText()
            HStack(spacing: 0) {
                ForEach(days) { peak in
                    let date = formatter.string(from: peak.day)
                    let value = peak.percent.map { ($0 / 100).formatted(.percent.precision(.fractionLength(0)).locale(uiLocale)) }
                    VStack(spacing: 2) {
                        Text(value ?? "–")
                            .foregroundStyle(peak.percent.flatMap(alertColor(for:)) ?? (value == nil ? Theme.dim : Theme.ring))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(date).foregroundStyle(Theme.dim)
                    }
                    .font(Theme.caption.monospacedDigit())
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(date)
                    .accessibilityValue(value ?? tr("No reading", "Sem leitura", "Sin lectura"))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
