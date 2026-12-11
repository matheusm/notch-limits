import SwiftUI

// Linha de uma conta no painel expandido do notch: anel, nome, etiquetas e uma barra por janela de limite

struct NotchAccountRow: View {
    let account: Account
    let usage: Usage?
    let isBest: Bool
    var history: [DailyQuotaPeak] = []
    var compact = false

    var body: some View {
        HStack(alignment: compact ? .center : .top, spacing: compact ? 10 : 14) {
            RingIcon(
                percent: usage?.peak,
                glyph: account.glyph,
                tint: .white,
                progressTint: usage?.peak.flatMap(alertColor(for:)) ?? Theme.ring,
                size: compact ? 20 : 36
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(account.name)
                        .font(compact ? Theme.title : Theme.panelHeading)
                        .lineLimit(1)
                        .help(account.name)
                    if compact && isBest { bestTag }
                    Spacer()
                    if let peak = usage?.peak {
                        Text("\(Int(peak.rounded()))%")
                            .font(compact ? Theme.figure : Theme.panelFigure)
                            .foregroundStyle(alertColor(for: peak) ?? .white)
                    } else if compact {
                        Text("–").font(Theme.body).foregroundStyle(Theme.dim)
                            .accessibilityLabel(tr("No reading", "Sem leitura", "Sin lectura"))
                    }
                }

                if !compact {
                    metadata
                    if let err = usage?.visibleError { WarningLine(err) }
                    if let usage, !usage.windows.isEmpty {
                        windowRows(usage)
                    } else if usage == nil {
                        ProgressView().controlSize(.small)
                    }
                    if !history.isEmpty { QuotaHistoryRow(days: history) }
                }
            }
        }
    }

    private var bestTag: some View {
        Tag(bestNowLabel, filled: true).help(bestNowHelp(account.provider))
    }

    @ViewBuilder
    private var metadata: some View {
        let plan = usage?.plan.flatMap { $0.isEmpty ? nil : $0 }
        if plan != nil || usage?.updatedAt != nil || isBest {
            HStack(spacing: 6) {
                if let plan { Tag(plan) }
                if let usage, let date = usage.updatedAt {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        let age = ageText(date)
                        let restored = tr("Restored reading", "Leitura restaurada", "Lectura restaurada")
                        Text(usage.isRestored ? "\(restored) · \(age)" : age)
                            .font(Theme.caption)
                            .foregroundStyle(usage.isStale ? Theme.warning : Theme.dim)
                    }
                }
                Spacer(minLength: 0)
                if isBest { bestTag.fixedSize() }
            }
        }
    }
}

extension NotchAccountRow {
    /// Colunas de largura fixa para as barras alinharem entre contas. O ritmo usa Date() aqui, na borda;
    /// o painel redesenha a cada atualização (60 s), o bastante para um texto com minutos
    private func windowRows(_ usage: Usage) -> some View {
        let now = Date()
        let labelWidth: CGFloat = 55
        let columnSpacing: CGFloat = 8
        return VStack(spacing: 7) {
            ForEach(usage.windows) { limit in
                let windowPace = pace(of: limit, in: usage, now: now)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: columnSpacing) {
                        Text(limit.shortLabel).font(Theme.body).foregroundStyle(Theme.dim)
                            .frame(width: labelWidth, alignment: .leading)
                        UsageBar(percent: limit.percent, expected: windowPace?.expected)
                        Text("\(Int(limit.percent.rounded()))%")
                            .font(Theme.body.weight(.medium).monospacedDigit())
                            .frame(width: 42, alignment: .trailing)
                        Text(resetText(limit.resetsAt, short: true, countdown: limit.isSession))
                            .font(Theme.caption.monospacedDigit()).foregroundStyle(Theme.dim)
                            .frame(width: 96, alignment: .trailing)
                    }
                    if let limitAt = windowPace?.limitAt {
                        // a cor que a janela já tem: as palavras são o sinal, nunca uma cor nova
                        Text(paceText(limitAt)).font(Theme.caption)
                            .foregroundStyle(alertColor(for: limit.percent) ?? Theme.dim)
                            .padding(.leading, labelWidth + columnSpacing)
                    }
                }
            }
        }
    }
}

private struct UsageBar: View {
    let percent: Double
    let expected: Double?   // traço do ritmo uniforme; nil sem ritmo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let fill = alertColor(for: percent) ?? Theme.ring
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule().fill(LinearGradient(colors: [fill.opacity(0.75), fill], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(geo.size.width * min(percent, 100) / 100, percent > 0 ? 4 : 0))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: percent)
            }
            .overlay(alignment: .leading) {
                // overlay: o traço passa da barra de 4 pt sem mudar a altura da linha nem as colunas
                if let expected {
                    Capsule().fill(.white.opacity(0.55))
                        .frame(width: 1.5, height: 8)
                        .offset(x: geo.size.width * min(expected, 100) / 100 - 0.75)
                }
            }
        }
        .frame(height: 5)
        .frame(minWidth: 80, maxWidth: .infinity)
    }
}
