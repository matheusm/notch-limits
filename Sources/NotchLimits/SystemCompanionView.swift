import SwiftUI

struct SystemCompanionView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var waving = false

    var body: some View {
        VStack(spacing: 10) {
            Canvas { context, _ in
                let head = Path(roundedRect: CGRect(x: 15, y: 15, width: 48, height: 44), cornerRadius: 20)
                let antenna = Path { path in
                    path.move(to: CGPoint(x: 40, y: 19))
                    path.addQuadCurve(to: CGPoint(x: 52, y: 7), control: CGPoint(x: 40, y: 7))
                }
                context.stroke(antenna, with: .color(Theme.ring), lineWidth: 3)
                context.fill(Path(ellipseIn: CGRect(x: 50, y: 3, width: 8, height: 8)), with: .color(Theme.ring))
                context.fill(head, with: .color(Theme.ring))
                for x in [27.0, 44.0] {
                    let eye = CGRect(x: x, y: waving ? 35 : 30, width: 6, height: waving ? 4 : 10)
                    context.fill(Path(roundedRect: eye, cornerRadius: 3), with: .color(Theme.ground))
                }
            }
            .frame(width: 78, height: 64)
            .rotationEffect(.degrees(waving && !reduceMotion ? -8 : 0))
            .offset(y: waving && !reduceMotion ? -5 : 0)
            .accessibilityHidden(true)
            Chip(tr("Wave to Pip", "Acenar para Pip", "Saludar a Pip"), on: waving) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.55)) { waving.toggle() }
            }
        }
        .frame(width: 144, height: 132)
        .foregroundStyle(.white)
        .background(Theme.ground)
    }
}
