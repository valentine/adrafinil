import SwiftUI

// MARK: - Glass surfaces

extension View {
    /// Wraps the view in a Liquid Glass card with Adrafinil's standard radius. Pass `tint` to give
    /// the glass a warm cast (e.g. amber for the active hero). Before macOS 26 there is no Liquid
    /// Glass, so the card falls back to a material fill carrying the same tint, edged with a
    /// hairline stroke so it still reads as a bounded surface.
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = Theme.Radius.card, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            let glass: Glass = tint.map { .regular.tint($0) } ?? .regular
            glassEffect(glass, in: shape)
        } else {
            background(shape.fill(tint ?? Color.clear))
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.quaternary, lineWidth: 1))
        }
    }
}

/// `GlassEffectContainer` where Liquid Glass exists (macOS 26+), letting neighboring glass shapes
/// blend and morph into each other; a plain passthrough on older systems, where the fallback
/// material cards are independent surfaces and need no shared container.
struct GlassContainer<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

// MARK: - Glass button styles

extension View {
    /// `.buttonStyle(.glass)` on macOS 26; a capsule bordered button on older systems.
    @ViewBuilder
    func glassButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
    }

    /// `.buttonStyle(.glassProminent)` on macOS 26; a capsule prominent bordered button on older
    /// systems. The call site's `.tint` becomes the fill either way.
    @ViewBuilder
    func glassProminentButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }
}

// MARK: - Status dot

/// A small filled state indicator. `glow` adds a soft halo for the active state.
struct StatusDot: View {
    let color: Color
    var glow: Bool = false
    var diameter: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: diameter, height: diameter)
            .shadow(color: glow ? color.opacity(0.7) : .clear, radius: glow ? 4 : 0)
    }
}

// MARK: - State chip

/// A compact pill used for install state, detection, and tier badges.
struct StateChip: View {
    let text: String
    var systemImage: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(tint)
        .padding(.horizontal, Theme.Space.sm)
        .padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.15)))
    }
}

// MARK: - Popover menu item style

/// A full-width, left-aligned button with a subtle hover fill — the popover's primary action row
/// style (adapted from Phosphene's menu-item style). Use inside the popover's footer/menu.
struct PopoverMenuItemStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ItemBody(configuration: configuration)
    }

    private struct ItemBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Space.md)
                .padding(.vertical, Theme.Space.sm)
                .background(Theme.controlShape.fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                .contentShape(Theme.controlShape)
                .opacity(configuration.isPressed ? 0.55 : 1)
                .onHover { hovering = $0 }
        }
    }
}

extension ButtonStyle where Self == PopoverMenuItemStyle {
    static var popoverItem: PopoverMenuItemStyle {
        PopoverMenuItemStyle()
    }
}
