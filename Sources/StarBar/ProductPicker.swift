import SwiftUI

struct ProductPicker: View {
    let products: [Product]
    let icons: [String: NSImage]
    @Binding var selection: UUID?
    @Namespace private var highlight
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let active = products.first(where: { $0.id == selection }) ?? products.first {
            if products.count == 1 {
                title(active).font(.headline)
            } else {
                ViewThatFits(in: .horizontal) {
                    if products.count <= 3 {
                        HStack(spacing: 2) {
                            ForEach(products) { product in
                                let selected = product.id == active.id
                                Button { selection = product.id } label: {
                                    title(product)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(selected ? .primary : .secondary)
                                        .padding(.horizontal, 10).frame(height: 32)
                                        .background {
                                            if selected {
                                                Capsule().fill(scheme == .dark ? Color(white: 0.31) : .white)
                                                    .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
                                                    .matchedGeometryEffect(id: "active", in: highlight)
                                            }
                                        }
                                }
                                .buttonStyle(PanelButtonStyle())
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                        .padding(3).background(.primary.opacity(0.07), in: Capsule())
                        .fixedSize()
                        .animation(reduceMotion ? nil : PanelStyle.motion, value: active.id)
                    }
                    Menu {
                        Picker("Apps", selection: $selection) {
                            ForEach(products) { product in
                                Label { Text(product.name) } icon: { icon(product) }.tag(Optional(product.id))
                            }
                        }.pickerStyle(.inline).labelsHidden()
                    } label: {
                        title(active).font(.headline)
                    }
                    .menuStyle(.borderlessButton)
                    .labelStyle(.titleAndIcon)
                }
            }
        }
    }

    private func icon(_ product: Product) -> Image {
        Image(nsImage: icons[product.iconKey] ?? AppIcon.placeholder)
    }

    private func title(_ product: Product) -> some View {
        HStack(spacing: 6) {
            icon(product).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
            Text(product.name).lineLimit(1)
        }.help(product.name)
    }
}
