import AppKit
import SwiftUI

/// Horizontal carousel card for Related Anime on DetailsPage (matching gtk/related_card.py).
struct RelatedCardView: View {
    let related: RelatedAnimeDTO
    let onClick: () -> Void

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    @State private var loadedImage: NSImage?
    @State private var isHovered: Bool = false

    private let width: CGFloat = 116
    private let height: CGFloat = 162

    var body: some View {
        Button(action: onClick) {
            VStack(spacing: 4) {
                Group {
                    if let img = loadedImage {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            themeManager.colors.cardBackground
                            Image(systemName: "film")
                                .font(.title3)
                                .foregroundStyle(themeManager.colors.secondaryText.opacity(0.5))
                        }
                    }
                }
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(
                            isHovered ? themeManager.colors.accent.opacity(0.75) : Color.primary.opacity(0.1),
                            lineWidth: isHovered ? 2 : 1
                        )
                )
                .scaleEffect(isHovered ? 1.03 : 1.0)
                .animation(.easeOut(duration: 0.15), value: isHovered)

                if !related.badge.isEmpty {
                    Text(related.badge)
                        .font(.caption2)
                        .foregroundStyle(themeManager.colors.secondaryText)
                        .lineLimit(1)
                        .frame(width: width)
                }

                Text(related.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(themeManager.colors.primaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: width, height: 32, alignment: .top)
                    .help(related.title)
            }
            .padding(4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .task(id: "\(related.pictureUrl ?? "")-\(appState.refreshGeneration)") {
            guard let url = related.pictureUrl, !url.isEmpty else { return }
            loadedImage = await PythonBridge.shared.fetchImage(url: url)
        }
    }
}
