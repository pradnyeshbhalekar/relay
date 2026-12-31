import SwiftUI

/// The paired phone, seen from the back. Drawn in millimetres, so the parts sit where they do on the real one.
struct PhonePicture: View {
    /// What the phone calls itself, such as "Pixel 10a". Nil until it has connected once.
    let model: String?
    var isConnected = true
    var height: CGFloat = 132

    private static let size = CGSize(width: 73, height: 153.9)
    private var isPixel10a: Bool { model == "Pixel 10a" }

    var body: some View {
        ZStack {
            Canvas { context, size in
                context.scaleBy(x: size.height / Self.size.height, y: size.height / Self.size.height)
                // Room for the side buttons.
                context.translateBy(x: 1, y: 0)
                if isPixel10a { Self.pixel10a(context) } else { Self.other(context) }
            }
            if !isPixel10a {
                Image("MenuBarIcon").resizable().scaledToFit().foregroundStyle(.white.opacity(0.85))
                    .frame(width: height * 0.17)
            }
        }
        .frame(width: height * (Self.size.width + 2) / Self.size.height, height: height)
        .saturation(isConnected ? 1 : 0)
        .opacity(isConnected ? 1 : 0.45)
        .accessibilityHidden(true)
    }

    private static func pixel10a(_ context: GraphicsContext) {
        body(context, corner: 12.5, back: 0x3B3F3E, rim: 0x737A78, buttons: [(43, 12), (62, 21)])
        context.fill(pill(6.8, 11.3, 30.7, 19.7), with: .color(hex(0x060707)))
        context.stroke(pill(6.8, 11.3, 30.7, 19.7), with: .color(.white.opacity(0.12)), lineWidth: 0.6)
        lens(context, x: 15.3, y: 21.1, radius: 4.3)
        lens(context, x: 28.6, y: 21.1, radius: 4.3)
        context.fill(circle(46.2, 21.4, 2.6), with: .color(hex(0xD9D8D2)))
        // The G is only a shade darker than the back.
        var g = Path()
        g.addArc(center: CGPoint(x: 36.5, y: 77), radius: 5.2, startAngle: .degrees(0), endAngle: .degrees(315), clockwise: false)
        g.move(to: CGPoint(x: 36.5, y: 77))
        g.addLine(to: CGPoint(x: 43.2, y: 77))
        context.stroke(g, with: .color(hex(0x232626)), lineWidth: 3)
    }

    /// Any other phone. Not a real model, so it's in Relay's blue.
    private static func other(_ context: GraphicsContext) {
        body(context, corner: 13, back: 0x2F6BFF, rim: 0x8DB0FF, buttons: [(40, 20)])
        context.fill(pill(8, 9, 19, 42), with: .color(hex(0x1B47BD)))
        lens(context, x: 17.5, y: 19, radius: 6.2)
        lens(context, x: 17.5, y: 41, radius: 6.2)
        context.fill(circle(35, 15, 2.4), with: .color(hex(0xFFE9B8)))
    }

    private static func body(
        _ context: GraphicsContext, corner: CGFloat, back: UInt32, rim: UInt32, buttons: [(y: CGFloat, length: CGFloat)]
    ) {
        for button in buttons {
            context.fill(Path(roundedRect: CGRect(x: -0.9, y: button.y, width: 3, height: button.length), cornerRadius: 0.9),
                with: .color(hex(rim)))
        }
        let outer = CGRect(origin: .zero, size: size)
        context.fill(Path(roundedRect: outer, cornerRadius: corner, style: .continuous), with: .color(hex(rim)))
        context.fill(
            Path(roundedRect: outer.insetBy(dx: 1.4, dy: 1.4), cornerRadius: corner - 1.4, style: .continuous),
            with: .color(hex(back)))
    }

    private static func lens(_ context: GraphicsContext, x: CGFloat, y: CGFloat, radius: CGFloat) {
        context.fill(circle(x, y, radius), with: .color(hex(0x23272E)))
        context.fill(circle(x, y, radius * 0.62), with: .color(hex(0x0B0D12)))
        context.fill(circle(x - radius * 0.2, y - radius * 0.22, radius * 0.2), with: .color(hex(0x8FA6D8)))
    }

    private static func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: min(width, height) / 2)
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
