import SwiftUI

/// Draws the dock. Only draws: clicks and hovers are handled by `DockEventView`.
struct DockView: View {
    let model: DockModel
    /// Space between the dock and the screen edge.
    static let gap: CGFloat = 8
    /// Room around the dock, for its shadow and lifted icons.
    static let margin: CGFloat = 24

    private static let move = Animation.spring(duration: 0.28, bounce: 0.18)

    var body: some View {
        let layout = model.layout
        let entries = model.shown
        ZStack(alignment: .topLeading) {
            GlassBackground(theme: model.settings.theme, cornerRadius: layout.cornerRadius)
            PointerLight(model: model, cornerRadius: layout.cornerRadius)
            if let corner = model.hotCorner { CornerGrip(corner: corner, radius: layout.cornerRadius).transition(.opacity) }
            if layout.hasSeparator {
                Capsule().fill(.primary.opacity(0.2))
                    .frame(width: 1, height: layout.icon * 0.6)
                    .offset(x: layout.separatorX - 0.5, y: layout.topPadding + layout.icon * 0.2)
                    .transition(.opacity)
            }
            IconRow(layout: layout) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    IconView(model: model, entry: entry, size: layout.icon, index: index)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        // Almost invisible, but it makes the gap below part of the dock: the
        // mouse can rest on the screen edge, and clicks there still count.
        .padding(.bottom, Self.gap)
        .background(Color.black.opacity(0.01))
        // While resizing, the corner has to stay under the mouse: no easing.
        .animation(model.isResizing ? nil : Self.move, value: layout)
        .animation(.easeOut(duration: 0.12), value: model.hotCorner)
        .animation(Self.move, value: entries.map(\.id))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

private struct IconRow: Layout {
    let layout: DockLayout

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: layout.width, height: layout.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = ProposedViewSize(width: layout.icon, height: layout.icon)
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + layout.x(i), y: bounds.minY + layout.topPadding), proposal: size)
        }
    }
}

private struct IconView: View {
    let model: DockModel
    let entry: DockEntry
    let size: CGFloat
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let hovered = model.hoveredID == entry.id && model.drag == nil
        let pressed = model.pressedID == entry.id
        let revealed = model.isRevealed || reduceMotion
        Image(nsImage: entry.icon)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) {
                if let path = entry.url?.path, let badge = model.badges[path] { BadgeView(text: badge, icon: size) }
            }
            .brightness(pressed ? -0.18 : 0)
            .scaleEffect(pressed ? 0.93 : hovered ? 1.07 : 1, anchor: .bottom)
            .offset(y: hovered && !pressed && !reduceMotion ? -3 : 0)
            .animation(.spring(duration: 0.2, bounce: 0.35), value: hovered)
            .animation(.easeOut(duration: 0.08), value: pressed)
            // Entrance: a quick ripple from the left. Clickable from the first frame.
            .offset(y: revealed ? 0 : 9)
            .opacity(revealed ? 1 : 0)
            .animation(revealed ? .spring(duration: 0.22, bounce: 0.3).delay(Double(index) * 0.007) : nil, value: revealed)
            .modifier(LaunchPulse(on: model.launching.contains(entry.id)))
            // The dragged icon follows the mouse in its own window; here it's a gap.
            .opacity(model.drag?.entry.id == entry.id ? 0 : 1)
            .accessibilityElement()
            .accessibilityLabel(entry.name)
            .accessibilityValue([entry.isRunning ? "Running" : nil, entry.url.flatMap { model.badges[$0.path] }].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.activate(entry) }
    }
}

private struct BadgeView: View {
    let text: String
    let icon: CGFloat

    var body: some View {
        let height = max(12, icon * 0.34)
        Text(text)
            .font(.system(size: height * 0.68, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, height * 0.28)
            .frame(minWidth: height, minHeight: height, maxHeight: height)
            .background(Capsule().fill(Color(red: 0.93, green: 0.2, blue: 0.18)))
            .fixedSize()
            .offset(x: height * 0.3, y: -height * 0.25)
    }
}

/// A gentle fade in and out while an app is starting.
private struct LaunchPulse: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content.phaseAnimator([1.0, 0.45]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.4) }
        } else {
            content
        }
    }
}

/// Lights up a corner that can be dragged.
private struct CornerGrip: View {
    let corner: DockLayout.Corner
    let radius: CGFloat

    var body: some View {
        GeometryReader { geo in
            Path { p in
                p.addArc(center: CGPoint(x: radius, y: radius), radius: radius - 1.5,
                         startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            }
            .stroke(.white.opacity(0.95), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .shadow(color: .black.opacity(0.35), radius: 2)
            .frame(width: geo.size.width, height: geo.size.height)
            .scaleEffect(x: corner == .left ? 1 : -1, anchor: .center)
        }
    }
}

/// A soft light in the glass that follows the mouse.
private struct PointerLight: View {
    let model: DockModel
    let cornerRadius: CGFloat

    var body: some View {
        GeometryReader { geo in
            RadialGradient(colors: [.white.opacity(0.26), .white.opacity(0)],
                           center: UnitPoint(x: (model.pointerX ?? geo.size.width / 2) / geo.size.width, y: 1),
                           startRadius: 0, endRadius: geo.size.height * 1.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .blendMode(.plusLighter)
        .opacity(model.pointerX == nil ? 0 : 1)
        .animation(.easeOut(duration: 0.2), value: model.pointerX == nil)
    }
}

/// The name above a hovered icon.
struct NameLabel: View {
    let text: String
    let theme: ThemeSettings

    var body: some View {
        // Text needs a calmer background than icons do.
        var theme = theme
        theme.clarity = 0
        theme.glass = .frosted
        return label(theme)
    }

    private func label(_ theme: ThemeSettings) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(GlassBackground(theme: theme, cornerRadius: 11))
            .fixedSize()
            .padding(8)
    }
}
