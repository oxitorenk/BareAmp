import SwiftUI

struct SilverGrille: View {
    let scale: CGFloat

    var body: some View {
        Canvas { context, size in
            var graphics = context
            graphics.scaleBy(x: scale, y: scale)
            let width = size.width / scale
            let height = size.height / scale
            // The reference grille uses an 8×6 weave with two bright warp threads.
            var warp = Path()
            var weft = Path()
            var shadows = Path()
            for x in stride(from: CGFloat.zero, to: width + 8, by: 8) {
                for offset: CGFloat in [1, 3] {
                    warp.move(to: CGPoint(x: x + offset, y: 0))
                    warp.addLine(to: CGPoint(x: x + offset, y: height))
                }
                for y in stride(from: CGFloat.zero, to: height, by: 3) {
                    shadows.move(to: CGPoint(x: x + 4.5, y: y))
                    shadows.addLine(to: CGPoint(x: x + 4.5, y: y + 2))
                }
            }
            for y in stride(from: CGFloat(2), to: height, by: 3) {
                weft.move(to: CGPoint(x: 0, y: y))
                weft.addLine(to: CGPoint(x: width, y: y))
            }
            graphics.fill(Path(CGRect(x: 0, y: 0, width: width, height: height)), with: .color(Color(rgb: 0x52544c)))
            graphics.stroke(warp, with: .color(Color(rgb: 0xc4c3ae)), lineWidth: 1)
            graphics.stroke(weft, with: .color(Color(rgb: 0x9a9c8a)), lineWidth: 1)
            graphics.stroke(shadows, with: .color(Color(rgb: 0x353830)), lineWidth: 2)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Color(rgb: 0xa8a897)).frame(height: 3 * scale)
        }
        .accessibilityHidden(true)
    }
}
