import SwiftUI

struct TwinCabinetFrame: View {
    let seam: CGFloat
    let scale: CGFloat

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            let railScale = min(1.15, scale)
            let opening = bounds.insetBy(dx: 25 * railScale, dy: 21 * railScale)
            let recess = Path(roundedRect: opening, cornerRadius: 10 * railScale)
            var rails = Path(bounds)
            rails.addPath(recess)
            let evenOdd = FillStyle(eoFill: true)
            context.fill(rails, with: .color(Color(rgb: 0x232322)), style: evenOdd)

            var texture = context
            texture.clip(to: rails, style: evenOdd)
            let step = max(3, 7 * railScale)
            var weave = Path()
            for x in stride(from: -size.height, through: size.width, by: step) {
                weave.move(to: CGPoint(x: x, y: size.height))
                weave.addLine(to: CGPoint(x: x + size.height * 0.73, y: 0))
            }
            texture.stroke(weave, with: .color(.white.opacity(0.045)), lineWidth: 2 * railScale)
            context.stroke(recess, with: .color(.black.opacity(0.65)), lineWidth: 3 * railScale)
            var interior = context
            interior.clip(to: recess)
            interior.stroke(recess, with: .color(.black.opacity(0.24)), lineWidth: 9 * railScale)
            interior.stroke(recess, with: .color(.black.opacity(0.28)), lineWidth: 5 * railScale)

            guard size.width >= 700 else { return }
            let margin = 20 * railScale
            let radius = 7 * railScale
            for x in [opening.minX + margin, opening.maxX - margin] {
                for y in [opening.minY + margin, seam - margin] {
                    let screw = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                    context.fill(screw, with: .linearGradient(
                        Gradient(colors: [Color(rgb: 0x6d6e70), Color(rgb: 0x29292b)]),
                        startPoint: CGPoint(x: x - radius, y: y - radius),
                        endPoint: CGPoint(x: x + radius, y: y + radius)
                    ))
                    context.stroke(screw, with: .color(.black.opacity(0.75)), lineWidth: 1)
                    var slot = Path()
                    slot.move(to: CGPoint(x: x - radius * 0.67, y: y - radius * 0.67))
                    slot.addLine(to: CGPoint(x: x + radius * 0.67, y: y + radius * 0.67))
                    context.stroke(slot, with: .color(.black.opacity(0.78)), lineWidth: 2 * railScale)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
