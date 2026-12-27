import SwiftUI

enum Palette {
    static let pine = Color(red: 0.045, green: 0.237, blue: 0.20)
    static let leaf = Color(red: 0.85, green: 0.98, blue: 0.64)
    static let mint = Color(red: 0.52, green: 0.89, blue: 0.73)
    static let sand = Color(red: 1, green: 0.77, blue: 0.52)
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .init(red: 0.91, green: 0.96, blue: 0.92, alpha: 1) :
            .init(red: 0.065, green: 0.18, blue: 0.16, alpha: 1)
    })
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .init(red: 0.60, green: 0.92, blue: 0.72, alpha: 1) :
            .init(red: 0.02, green: 0.38, blue: 0.27, alpha: 1)
    })
    static let detail = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .init(red: 0.74, green: 0.8, blue: 0.76, alpha: 1) :
            .init(red: 0.30, green: 0.39, blue: 0.36, alpha: 1)
    })
    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .init(red: 0.10, green: 0.15, blue: 0.14, alpha: 1) : .white
    })
    static let paper = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .init(red: 0.045, green: 0.086, blue: 0.078, alpha: 1) :
            .init(red: 0.947, green: 0.959, blue: 0.931, alpha: 1)
    })
    static let lavender = Color(red: 0.78, green: 0.77, blue: 1)
    static let coral = Color(red: 1.0, green: 0.64, blue: 0.52)
    static let modes = [leaf, mint, coral, lavender, sand]
}

/// Five ridges, one per modality. Shape variations give each recording its own cover.
struct Landscape: View {
    var variant = 0
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let colors: [[Color]] = [
                [Color(red: 0.04, green: 0.24, blue: 0.20), Palette.leaf, Palette.mint],
                [Color(red: 0.18, green: 0.20, blue: 0.36), Palette.lavender, Color(red: 0.6, green: 0.71, blue: 1)],
                [Color(red: 0.32, green: 0.18, blue: 0.22), Palette.sand, Palette.coral],
                [Color(red: 0.055, green: 0.24, blue: 0.28), Palette.mint, Palette.lavender]
            ]
            let c = colors[variant % colors.count]
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(c[0]))
            let r = min(w * 0.105, h * 0.18)
            let sun = CGPoint(x: w * 0.825, y: h * 0.28)
            for i in [3, 2, 1, 0] {
                let radius = r * (1 + 0.25 * CGFloat(i))
                let ring = Path(ellipseIn: CGRect(x: sun.x-radius, y: sun.y-radius, width: radius*2, height: radius*2))
                if i == 0 { context.fill(ring, with: .color(c[1])) }
                else { context.stroke(ring, with: .color(c[1].opacity(0.20)), lineWidth: 0.8) }
            }
            for i in 0..<5 {
                let offset = CGFloat(i) * 0.115
                let base = CGFloat(0.72 + Double(variant) * 0.015)
                let delta = CGFloat(sin(Double(i + variant))) * 0.17
                var path = Path()
                path.move(to: CGPoint(x: -1, y: h * (base + offset)))
                path.addCurve(to: CGPoint(x: w+1, y: h * (0.25 + offset)),
                              control1: CGPoint(x: w * 0.55, y: h * (base + 0.18 + delta + offset)),
                              control2: CGPoint(x: w * 0.65, y: h * (0.11 + offset - delta)))
                path.addLine(to: CGPoint(x: w + 1, y: h + 1))
                path.addLine(to: CGPoint(x: -1, y: h + 1))
                path.closeSubpath()
                context.fill(path, with: .color(c[0]))
                context.fill(path, with: .linearGradient(Gradient(colors: [c[0], c[2].opacity(0.52 - Double(i)*0.07)]),
                                                        startPoint: CGPoint(x: w*0.1, y: 0),
                                                        endPoint: CGPoint(x: w, y: 0)))
                context.stroke(path, with: .color(c[2].opacity(0.33)), lineWidth: 0.8)
            }
        }
        .accessibilityHidden(true)
    }
}

struct RowIcon: View {
    let name: String
    var size: CGFloat = 42
    var body: some View {
        Image(systemName: name).font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(Palette.accent)
            .frame(width: size, height: size)
            .background(Palette.accent.opacity(0.10), in: Circle()).accessibilityHidden(true)
    }
}

struct RowLabel: View {
    let icon, title, caption: String
    var body: some View {
        HStack(spacing: 13) {
            RowIcon(name: icon)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Palette.ink)
                Text(caption).font(.subheadline).foregroundStyle(Palette.detail)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }
}

extension View {
    func panel(_ padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.ink.opacity(0.055)))
    }

    func eyebrow() -> some View {
        self.font(.caption.weight(.bold)).tracking(1.35).textCase(.uppercase)
    }

    func paperList() -> some View {
        self.scrollContentBackground(.hidden).background(Palette.paper)
    }

    func actionFill(light: Bool = false) -> some View {
        self.font(.headline)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(light ? Palette.pine : Color.white)
            .background(light ? Palette.leaf : Palette.pine, in: Capsule())
            .contentShape(Capsule())
    }
}

struct Page<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content() }
                .frame(maxWidth: 610).padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 28)
                .frame(maxWidth: .infinity)
        }
        .background(Palette.paper.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
    }
}

struct SectionHeading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.title3.bold()).padding(.top, 5).accessibilityAddTraits(.isHeader) }
}

extension TimeInterval {
    var clockText: String {
        let n = Int(max(0, self.rounded(.up)))
        return String(format: "%d:%02d", n / 60, n % 60)
    }
}
