import AppKit
import SwiftUI

// MARK: - Background

/// The frosted theme's popover background: the same behind-window blur NSPopover and the
/// system menu-bar menus (Wi-Fi, Control Center) use.
struct FrostedBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover

    /// A little larger than the popover window's own corners, so the blur never shows
    /// square corners even where the window doesn't clip its content.
    var cornerRadius: CGFloat = 18

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        // Stay frosted when another app is active (menu-bar popovers rarely are key).
        view.state = .active
        view.maskImage = Self.roundedMask(radius: cornerRadius)
        return view
    }

    /// A stretchable rounded-rect mask (the standard way to round an NSVisualEffectView).
    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

extension View {
    /// The popover's root: sets the theme for everything inside and draws its background.
    func appThemeRoot(_ theme: AppTheme) -> some View {
        environment(\.appTheme, theme)
            .background {
                if theme == .frosted {
                    FrostedBackground().ignoresSafeArea()
                }
            }
    }

    /// The primary button look: glass in Liquid Glass, a soft filled button when frosted.
    func themedButtonStyle() -> some View {
        modifier(ThemedButtonStyleModifier())
    }

    /// Small grouped surfaces (toolbar icon clusters).
    func themedSurface(cornerRadius: CGFloat = 8) -> some View {
        modifier(ThemedSurfaceModifier(cornerRadius: cornerRadius))
    }

    /// Account cards.
    func themedCard(cornerRadius: CGFloat = 10) -> some View {
        modifier(ThemedCardModifier(cornerRadius: cornerRadius))
    }
}

// MARK: - Buttons

private struct ThemedButtonStyleModifier: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        switch theme {
        case .liquidGlass:
            content.buttonStyle(.glass)
        case .frosted:
            content.buttonStyle(FrostedButtonStyle())
        }
    }
}

/// Like the chips in system menus: a quiet rounded fill that darkens when pressed.
struct FrostedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.2 : (isHovered ? 0.14 : 0.1)))
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

// MARK: - Surfaces

private struct ThemedSurfaceModifier: ViewModifier {
    @Environment(\.appTheme) private var theme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content.background {
            switch theme {
            case .liquidGlass:
                shape
                    .fill(.ultraThinMaterial)
                    .overlay { shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5) }
            case .frosted:
                shape.fill(Color.primary.opacity(0.08))
            }
        }
    }
}

private struct ThemedCardModifier: ViewModifier {
    @Environment(\.appTheme) private var theme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content.background {
            switch theme {
            case .liquidGlass:
                shape.fill(
                    LinearGradient(
                        colors: [.primary.opacity(0.07), .primary.opacity(0.02)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            case .frosted:
                // Like the grouped sections of the Wi-Fi menu: flat, faint, a hairline edge.
                shape
                    .fill(Color.primary.opacity(0.06))
                    .overlay { shape.strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5) }
            }
        }
    }
}
