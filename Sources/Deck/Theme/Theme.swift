import AppKit
import SwiftUI

/// A named colour scheme.
struct ThemePreset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let colors: [RGB]
    let accent: RGB

    static let all: [ThemePreset] = [
        preset("midnight", "Midnight", ["#0F0C29", "#302B63", "#24243E", "#6A3093"], accent: "#9D7BFF"),
        preset("aurora", "Aurora", ["#00C9A7", "#00A3E0", "#7B2FF7", "#10133A"], accent: "#2EF2C4"),
        preset("ocean", "Ocean", ["#1CB5E0", "#000851", "#2C5364", "#43C6AC"], accent: "#3FD0FF"),
        preset("sunset", "Sunset", ["#FF5F6D", "#FFC371", "#C33764", "#1D2671"], accent: "#FF8A5C"),
        preset("neon", "Neon", ["#FF00C8", "#00E5FF", "#6A00FF", "#0A0018"], accent: "#FF3DDB"),
        preset("forest", "Forest", ["#134E5E", "#71B280", "#0B3D2E", "#A8E063"], accent: "#8BE07A"),
        preset("lava", "Lava", ["#F12711", "#F5AF19", "#8E0E00", "#1F1C18"], accent: "#FF6A2B"),
        preset("candy", "Candy", ["#FF9A9E", "#A18CD1", "#FBC2EB", "#84FAB0"], accent: "#FF6FB5"),
        preset("peach", "Peach", ["#FFB88C", "#DE6262", "#FFDDE1", "#EE9CA7"], accent: "#FF7E67"),
        preset("mono", "Mono", ["#232526", "#414345", "#0B0B0C", "#5B5B60"], accent: "#E8E8ED"),
    ]

    static func preset(_ id: String, _ name: String, _ hex: [String], accent: String) -> ThemePreset {
        ThemePreset(id: id, name: name, colors: hex.map(RGB.init(hex:)), accent: RGB(hex: accent))
    }

    static func named(_ id: String) -> ThemePreset { all.first { $0.id == id } ?? all[0] }
}

/// Appearance settings, stored inside `DeckSettings`.
struct ThemeSettings: Codable, Hashable, Sendable {
    /// What the glass is made of, before any colour.
    enum Base: String, Codable, CaseIterable, Sendable {
        /// Untouched Liquid Glass: takes its colour from what's below, and
        /// light or dark from the system.
        case adaptive
        case white, gray, black
    }
    enum Glass: String, Codable, CaseIterable, Sendable { case clear, frosted }

    var base = Base.adaptive
    var glass = Glass.clear
    /// How much of what's below shows through unblurred. 0 = pure glass.
    var clarity = 0.35
    var presetID = "midnight"
    /// nil = the theme's own accent.
    var accentHex: String?
    /// How much of the theme's colour is in the glass. 0 = none.
    var tint = 0.0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        base = c.value(.base, base)
        glass = c.value(.glass, glass)
        clarity = c.value(.clarity, clarity).clamped(to: 0...1)
        presetID = c.value(.presetID, presetID)
        accentHex = c.value(.accentHex, accentHex)
        tint = c.value(.tint, tint).clamped(to: 0...1)
    }

    var preset: ThemePreset { ThemePreset.named(presetID) }
    var accent: RGB { accentHex.map(RGB.init(hex:)) ?? preset.accent }

    /// Readable in both modes: deeper on light glass, brighter on dark.
    var accentColor: Color {
        let light = accent.forLightBackground.nsColor, dark = accent.forDarkBackground.nsColor
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    var nsAppearance: NSAppearance? {
        switch base {
        case .adaptive: nil
        case .white: NSAppearance(named: .aqua)
        case .gray, .black: NSAppearance(named: .darkAqua)
        }
    }

    /// The base shade, with the theme's colour mixed in.
    var glassTint: Color? {
        let shade: Color? = switch base {
        case .adaptive: nil
        case .white: .white.opacity(0.35)
        case .gray: Color(white: 0.5).opacity(0.4)
        case .black: .black.opacity(0.5)
        }
        guard tint > 0 else { return shade }
        let colour = accent.color.opacity(0.12 + tint * 0.5)
        return shade.map { $0.mix(with: colour, by: 0.25 + tint * 0.6) } ?? colour
    }
}

enum AccentSwatches {
    static let all: [String] = [
        "#9D7BFF", "#FF4F8B", "#FF3B30", "#FF8A00", "#FFD60A", "#34C759",
        "#2EF2C4", "#00C7FF", "#0A84FF", "#5E5CE6", "#BF5AF2", "#E8E8ED",
    ]
}

/// Liquid Glass on macOS 26 and later, the classic blur before.
struct GlassBackground: View {
    let theme: ThemeSettings
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            if #available(macOS 26, *) {
                Color.clear.glassEffect((theme.glass == .clear ? Glass.clear : .regular).tint(theme.glassTint), in: shape)
            } else {
                BlurView(material: theme.glass == .clear ? .hudWindow : .popover)
                    .overlay(theme.glassTint ?? .clear)
                    .clipShape(shape)
            }
        }
        .opacity(1 - theme.clarity * 0.8)
        .overlay(rim(shape))
    }

    /// Light catching the edge, strongest at two opposite corners.
    private func rim(_ shape: RoundedRectangle) -> some View {
        shape.strokeBorder(
            LinearGradient(stops: [.init(color: .white.opacity(0.5), location: 0), .init(color: .white.opacity(0.12), location: 0.3),
                                   .init(color: .white.opacity(0.08), location: 0.7), .init(color: .white.opacity(0.35), location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            .blendMode(.plusLighter)
    }
}

private struct BlurView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active // the dock's window is never key, which would dull it
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}
