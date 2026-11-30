import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Shared Glass UI design tokens and surface styling for Roam Control (0.9.5+).
enum RoamGlassTokens {
    static let cardCornerRadius: CGFloat = 24
    static let modalCornerRadius: CGFloat = 32
    static let subcardCornerRadius: CGFloat = 14
    static let defaultCircleSize: CGFloat = 44

    static func rimGradient(for colorScheme: ColorScheme, reduceTransparency: Bool) -> LinearGradient {
        if reduceTransparency {
            let stroke = colorScheme == .dark
                ? Color.white.opacity(0.20)
                : Color.black.opacity(0.14)
            return LinearGradient(colors: [stroke, stroke], startPoint: .topLeading, endPoint: .bottomTrailing)
        }

        let leading = colorScheme == .dark
            ? Color.white.opacity(0.28)
            : Color.white.opacity(0.70)
        let trailing = colorScheme == .dark
            ? Color.white.opacity(0.08)
            : Color.black.opacity(0.08)

        return LinearGradient(
            colors: [leading, trailing],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func shadowColor(for colorScheme: ColorScheme, emphasis: ShadowEmphasis) -> Color {
        switch (colorScheme, emphasis) {
        case (.dark, .card):
            Color.black.opacity(0.36)
        case (.light, .card):
            Color.black.opacity(0.14)
        case (.dark, .control):
            Color.black.opacity(0.28)
        case (.light, .control):
            Color.black.opacity(0.10)
        case (_, .none):
            .clear
        @unknown default:
            Color.black.opacity(0.18)
        }
    }

    static var opaqueCardFill: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemGroupedBackground)
        #else
        Color.secondary.opacity(0.16)
        #endif
    }

    static var opaqueSubcardFill: Color {
        #if canImport(UIKit)
        Color(uiColor: .tertiarySystemGroupedBackground)
        #else
        Color.secondary.opacity(0.10)
        #endif
    }

    enum ShadowEmphasis {
        case card
        case control
        case none
    }
}

/// Primary floating glass card surface (bottom map sheets, overlays, modals).
struct RoamGlassCardModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    let cornerRadius: CGFloat
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if reduceTransparency {
            content
                .background(RoamGlassTokens.opaqueCardFill, in: shape)
                .overlay {
                    shape.strokeBorder(
                        RoamGlassTokens.rimGradient(for: colorScheme, reduceTransparency: true),
                        lineWidth: 1
                    )
                }
                .shadow(
                    color: RoamGlassTokens.shadowColor(for: colorScheme, emphasis: .card),
                    radius: 18,
                    y: 8
                )
        } else {
            content
                .roamNativeGlassSurface(in: shape, tint: tint, interactive: interactive)
                .overlay {
                    shape.strokeBorder(
                        RoamGlassTokens.rimGradient(for: colorScheme, reduceTransparency: false),
                        lineWidth: 0.75
                    )
                }
                .shadow(
                    color: RoamGlassTokens.shadowColor(for: colorScheme, emphasis: .card),
                    radius: 20,
                    y: 10
                )
        }
    }
}

/// Capsule glass surface for status pills, floating badges, and quick controls.
struct RoamGlassPillModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        let shape = Capsule()

        if reduceTransparency {
            content
                .background(RoamGlassTokens.opaqueCardFill, in: shape)
                .overlay {
                    shape.strokeBorder(
                        RoamGlassTokens.rimGradient(for: colorScheme, reduceTransparency: true),
                        lineWidth: 1
                    )
                }
                .shadow(
                    color: RoamGlassTokens.shadowColor(for: colorScheme, emphasis: .control),
                    radius: 10,
                    y: 4
                )
        } else {
            content
                .roamNativeGlassSurface(in: shape, tint: tint, interactive: interactive)
                .overlay {
                    shape.strokeBorder(
                        RoamGlassTokens.rimGradient(for: colorScheme, reduceTransparency: false),
                        lineWidth: 0.75
                    )
                }
                .shadow(
                    color: RoamGlassTokens.shadowColor(for: colorScheme, emphasis: .control),
                    radius: 10,
                    y: 4
                )
        }
    }
}

/// Circular glass surface for floating map action buttons and compact icon controls.
struct RoamGlassCircleModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    let size: CGFloat?
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        let shape = Circle()

        Group {
            if let size {
                content.frame(width: size, height: size)
            } else {
                content
            }
        }
        .modifier(
            RoamGlassCircleSurfaceModifier(
                shape: shape,
                tint: tint,
                interactive: interactive,
                reduceTransparency: reduceTransparency,
                colorScheme: colorScheme
            )
        )
    }
}

private struct RoamGlassCircleSurfaceModifier: ViewModifier {
    let shape: Circle
    let tint: Color?
    let interactive: Bool
    let reduceTransparency: Bool
    let colorScheme: ColorScheme

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(RoamGlassTokens.opaqueCardFill, in: shape)
                .overlay {
                    shape.strokeBorder(
                        RoamGlassTokens.rimGradient(for: colorScheme, reduceTransparency: true),
                        lineWidth: 1
                    )
                }
                .shadow(
                    color: RoamGlassTokens.shadowColor(for: colorScheme, emphasis: .control),
                    radius: 10,
                    y: 4
                )
        } else {
            content
                .roamNativeGlassSurface(in: shape, tint: tint, interactive: interactive)
                .overlay {
                    shape.strokeBorder(
                        RoamGlassTokens.rimGradient(for: colorScheme, reduceTransparency: false),
                        lineWidth: 0.75
                    )
                }
                .shadow(
                    color: RoamGlassTokens.shadowColor(for: colorScheme, emphasis: .control),
                    radius: 10,
                    y: 4
                )
        }
    }
}

/// Recessed translucent subcard surface designed to sit cleanly inside a glass card or grouped screen.
/// Avoids double-refractive glass nesting while keeping crisp contrast in light and dark themes.
struct RoamGlassSubcardModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    let cornerRadius: CGFloat
    let tint: Color?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if reduceTransparency {
            content
                .background(RoamGlassTokens.opaqueSubcardFill, in: shape)
                .overlay {
                    if let tint {
                        shape.fill(tint.opacity(colorScheme == .dark ? 0.14 : 0.08))
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10),
                        lineWidth: 0.75
                    )
                }
        } else {
            content
                .background {
                    shape
                        .fill(.thinMaterial)
                        .overlay {
                            shape.fill(
                                (tint ?? (colorScheme == .dark ? Color.white : Color.black))
                                    .opacity(tint != nil ? (colorScheme == .dark ? 0.14 : 0.08) : (colorScheme == .dark ? 0.04 : 0.03))
                            )
                        }
                }
                .overlay {
                    shape.strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.07),
                        lineWidth: 0.75
                    )
                }
        }
    }
}

private extension View {
    @ViewBuilder
    func roamNativeGlassSurface<S: Shape>(
        in shape: S,
        tint: Color?,
        interactive: Bool
    ) -> some View {
        let baseGlass: Glass = {
            var glass = Glass.regular
            if let tint {
                glass = glass.tint(tint)
            }
            if interactive {
                glass = glass.interactive(true)
            }
            return glass
        }()
        self.glassEffect(baseGlass, in: shape)
    }
}

extension View {
    /// Applies Roam Control's primary floating glass card surface.
    func roamGlassCard(
        cornerRadius: CGFloat = RoamGlassTokens.cardCornerRadius,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(
            RoamGlassCardModifier(
                cornerRadius: cornerRadius,
                tint: tint,
                interactive: interactive
            )
        )
    }

    /// Applies Roam Control's floating capsule glass surface.
    func roamGlassPill(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(
            RoamGlassPillModifier(
                tint: tint,
                interactive: interactive
            )
        )
    }

    /// Applies Roam Control's floating circular glass button surface.
    func roamGlassCircle(
        size: CGFloat? = RoamGlassTokens.defaultCircleSize,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(
            RoamGlassCircleModifier(
                size: size,
                tint: tint,
                interactive: interactive
            )
        )
    }

    /// Applies Roam Control's recessed inner subcard surface for metric tiles and grouped content.
    func roamGlassSubcard(
        cornerRadius: CGFloat = RoamGlassTokens.subcardCornerRadius,
        tint: Color? = nil
    ) -> some View {
        modifier(
            RoamGlassSubcardModifier(
                cornerRadius: cornerRadius,
                tint: tint
            )
        )
    }
}
