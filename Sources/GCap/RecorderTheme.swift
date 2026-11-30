import SwiftUI

struct RecorderTheme {
    var isDark: Bool

    var canvas: Color { tone(0xEFF0FC, 0x121421) }
    var panel: Color { tone(0xFBFBFF, 0x1D2031) }
    var inset: Color { tone(0xEEEDFC, 0x272A42) }
    var control: Color { tone(0xF8F8FE, 0x26293D) }
    var border: Color { tone(0xDEE0F4, 0x393D58) }
    var accent: Color { tone(0x5545D7, 0xB4A7FF) }
    var muted: Color { tone(0x565B77, 0xB2B7D3) }
    var selected: Color { tone(0xEAE7FF, 0x332C58) }
    var shadow: Color { tone(0x363580, 0x070813).opacity(isDark ? 0.32 : 0.08) }

    var action: LinearGradient {
        LinearGradient(colors: [tone(0x766AF5, 0x7565ED), tone(0x5143D7, 0x5243BC)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var background: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [tone(0xF6F4FF, 0x16172A), canvas, tone(0xEDF2FC, 0x141D32)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Path { path in
                    path.move(to: CGPoint(x: width * 0.23, y: 0))
                    path.addLine(to: CGPoint(x: width * 0.78, y: 0))
                    path.addCurve(to: CGPoint(x: width * 0.57, y: height * 0.19),
                                  control1: CGPoint(x: width * 0.73, y: height * 0.18),
                                  control2: CGPoint(x: width * 0.67, y: height * 0.23))
                    path.addQuadCurve(to: CGPoint(x: width * 0.23, y: 0),
                                      control: CGPoint(x: width * 0.43, y: height * 0.12))
                }
                .fill(LinearGradient(colors: [tone(0xDDD6FC, 0x29284E), tone(0xCDDDFB, 0x253657)],
                                     startPoint: .leading, endPoint: .trailing))
                Path { path in
                    path.move(to: CGPoint(x: width * 0.28, y: height * 0.24))
                    path.addQuadCurve(to: CGPoint(x: width * 0.55, y: height * 0.09),
                                      control: CGPoint(x: width * 0.44, y: -height * 0.05))
                    path.addQuadCurve(to: CGPoint(x: width * 0.84, y: height * 0.29),
                                      control: CGPoint(x: width * 0.67, y: height * 0.20))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [tone(0xD9D1FD, 0x352A59), .clear],
                                     startPoint: .top, endPoint: .bottom))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func tone(_ light: UInt32, _ dark: UInt32) -> Color {
        let hex = isDark ? dark : light
        return Color(red: Double(hex >> 16) / 255,
                     green: Double((hex >> 8) & 255) / 255,
                     blue: Double(hex & 255) / 255)
    }
}

struct RecorderActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    let theme: RecorderTheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? .white : theme.muted)
            .background {
                RoundedRectangle(cornerRadius: 10)
                    .fill(isEnabled ? AnyShapeStyle(theme.action) : AnyShapeStyle(theme.inset))
                    .opacity(configuration.isPressed ? 0.78 : 1)
            }
            .shadow(color: isEnabled ? theme.accent.opacity(0.24) : .clear, radius: 6, y: 3)
            .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}
