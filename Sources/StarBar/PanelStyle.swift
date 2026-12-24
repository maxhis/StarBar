import SwiftUI

enum PanelStyle {
    static let width: CGFloat = 412
    static let height: CGFloat = 572
    static let gold = Color(red: 1, green: 0.66, blue: 0.09)
    static let coral = Color(red: 0.95, green: 0.34, blue: 0.28)
    static let jade = Color(red: 0.10, green: 0.69, blue: 0.54)
    static let motion = Animation.spring(duration: 0.28, bounce: 0.13)
}

extension View {
    func panelSurface(radius: CGFloat = 18) -> some View {
        modifier(PanelSurface(radius: radius))
    }
}

private struct PanelSurface: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(scheme == .dark ? Color(white: 0.13).opacity(opaque ? 1 : 0.87)
                                        : .white.opacity(opaque ? 1 : 0.86), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(scheme == .dark ? 0.10 : 0.6)))
    }
}

struct PanelButtonStyle: ButtonStyle {
    var radius: CGFloat = 16
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .contentShape(shape)
            .background(.primary.opacity(configuration.isPressed ? 0.11 : hovered && enabled ? 0.055 : 0), in: shape)
            .opacity(enabled ? 1 : 0.52)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PanelIconButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                .frame(width: 34, height: 34)
        }
        .buttonStyle(PanelButtonStyle(radius: 17))
        .accessibilityLabel(title).help(title)
    }
}

struct ReviewStars: View {
    static func description(_ count: Int) -> String {
        String(appLocalized: "\(count) stars")
    }

    let stars: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: "star.fill")
                    .foregroundStyle(index > stars ? Color.primary.opacity(0.13) :
                                        (stars <= 2 ? PanelStyle.coral : PanelStyle.gold))
            }
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ReviewStars.description(stars))
    }
}

struct PanelSegments<Value: Hashable, Content: View>: View {
    let values: [Value]
    @Binding var selection: Value
    var height: CGFloat = 29
    @ViewBuilder let label: (Value) -> Content
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { value in
                let active = selection == value
                Button { selection = value } label: {
                    label(value)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(active ? (scheme == .dark ? Color.black : .white) : .secondary)
                        .frame(maxWidth: .infinity).frame(height: height)
                        .background {
                            if active {
                                Capsule().fill(scheme == .dark ? Color.white : Color(white: 0.15))
                                    .matchedGeometryEffect(id: "value", in: highlight)
                            }
                        }
                }
                .buttonStyle(PanelButtonStyle(radius: height / 2))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3).background(.primary.opacity(0.045), in: Capsule())
        .animation(reduceMotion ? nil : PanelStyle.motion, value: selection)
    }
}
