import SwiftUI

struct SwitcherView: View {
    @ObservedObject var state: SwitcherState
    let onClick: (Int) -> Void

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: SwitcherLayout.cardSpacing) {
                    ForEach(state.layout.rows, id: \.lowerBound) { row in
                        HStack(spacing: SwitcherLayout.cardSpacing) {
                            ForEach(row, id: \.self) { index in
                                if state.windows.indices.contains(index) {
                                    card(at: index)
                                }
                            }
                        }
                    }
                }
                .padding(SwitcherLayout.contentInset)
            }
            .scrollIndicators(.never)
            .onChange(of: state.selectedIndex) { _, index in
                if state.scrollsToSelection { scroll.scrollTo(index) }
            }
        }
        .panelBackground()
        .padding(SwitcherLayout.panelMargin)
    }

    private func card(at index: Int) -> some View {
        SwitcherCard(window: state.windows[index], isSelected: index == state.selectedIndex, previewSize: state.layout.previewSize)
            .equatable()
            .id(index)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active = phase { state.hover(over: index) }
            }
            .onTapGesture { onClick(index) }
    }
}

private struct SwitcherCard: View, Equatable {
    let window: WindowInfo
    let isSelected: Bool
    let previewSize: CGSize

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isSelected == rhs.isSelected && lhs.previewSize == rhs.previewSize && lhs.window.viewSnapshot == rhs.window.viewSnapshot
    }

    private static let imageRadius: CGFloat = 18.2
    private static let dimmed = 0.75

    private var appName: String { window.app.localizedName ?? "Unknown" }

    private var subtitle: String? {
        if window.isWindowlessApp {
            return String(localized: "No Open Windows", comment: "Label for running apps without any open windows in the window switcher")
        }
        guard let title = window.windowName, !title.isEmpty, title != appName else { return nil }
        return title
    }

    var body: some View {
        VStack(spacing: SwitcherLayout.headerSpacing) {
            header
            preview
                .opacity(isSelected ? 1 : Self.dimmed)
                .frame(width: previewSize.width, height: previewSize.height)
        }
        .frame(width: previewSize.width)
        .cardBackground(isSelected: isSelected)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Spacer(minLength: 8)
            if let icon = window.app.icon {
                let size: CGFloat = subtitle == nil ? 20 : SwitcherLayout.headerHeight
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(appName)
                if let subtitle {
                    Text(subtitle)
                        .foregroundStyle(.secondary)
                        .truncationMode(.middle)
                }
            }
            .lineLimit(1)
            .padding(.trailing, 8)
        }
        .padding(.horizontal, 3)
        .frame(height: SwitcherLayout.headerHeight)
    }

    @ViewBuilder
    private var preview: some View {
        if let image = window.image, !window.isWindowlessApp {
            let isAway = window.isMinimized || window.isHidden
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
                .opacity(isSelected && !isAway ? 1 : Self.dimmed)
                .overlay {
                    if isAway {
                        Image(systemName: "eye.slash")
                            .font(.largeTitle)
                            .shadow(radius: 2)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Self.imageRadius, style: .continuous))
        } else if let icon = window.app.icon {
            Image(nsImage: icon)
                .resizable()
                .scaledToFit()
                .padding(20)
        }
    }
}

private extension View {
    func panelBackground() -> some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        return clipShape(shape).glassEffect(.regular, in: shape)
    }

    func cardBackground(isSelected: Bool) -> some View {
        background {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            ZStack {
                shape.fill(.background.opacity(0.6))
                if isSelected {
                    shape.fill(.tint.opacity(0.4))
                    shape.strokeBorder(.tint, lineWidth: 2.5)
                } else {
                    shape.strokeBorder(.primary.opacity(0.1))
                }
            }
            .padding(-6)
        }
    }
}
