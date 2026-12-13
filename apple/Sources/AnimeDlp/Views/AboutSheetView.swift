#if os(macOS)
import AppKit
#endif
import SwiftUI

struct AboutSheetView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let meta = appState.metadata
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glass)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            ScrollView {
                VStack(spacing: 16) {
                    aboutAppIcon
                        .frame(width: 88, height: 88)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
                        )
                        .shadow(color: .black.opacity(0.28), radius: 10, y: 5)

                    VStack(spacing: 6) {
                        Text(meta.appName)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(themeManager.colors.primaryText)

                        Text("v\(meta.version)")
                            .font(.subheadline.monospaced())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .glassEffect(themeManager.barGlass, in: .capsule)

                        Text(meta.summary)
                            .font(.body)
                            .foregroundStyle(themeManager.colors.secondaryText)
                            .multilineTextAlignment(.center)
                            .padding(.top, 2)

                        Text("Разработчик: \(meta.developer)")
                            .font(.footnote)
                            .foregroundStyle(themeManager.colors.secondaryText)
                    }

                    // Links — adaptive: equal single-line pills horizontally when space allows,
                    // or uniform full-width stacked pills on narrow / mobile screens.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            aboutLinkButtons(meta: meta, fullWidth: false)
                        }

                        VStack(spacing: 10) {
                            aboutLinkButtons(meta: meta, fullWidth: true)
                        }
                        .frame(maxWidth: 320)
                    }

                    // Libraries section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Библиотеки и технологии")
                            .font(.headline)
                            .foregroundStyle(themeManager.colors.primaryText)
                            .padding(.leading, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(meta.libraries.enumerated()), id: \.element.id) { idx, lib in
                                HStack(alignment: .center, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(lib.name)
                                            .font(.callout.weight(.semibold))
                                            .foregroundStyle(themeManager.colors.primaryText)
                                        Text(lib.purpose)
                                            .font(.caption)
                                            .foregroundStyle(themeManager.colors.secondaryText)
                                    }
                                    Spacer()
                                    if let url = URL(string: lib.url) {
                                        Link(destination: url) {
                                            Image(systemName: "arrow.up.right.square")
                                                .foregroundStyle(themeManager.colors.accent)
                                        }
                                        .help(lib.url)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)

                                if idx < meta.libraries.count - 1 {
                                    Divider().padding(.leading, 14)
                                }
                            }
                        }
                        .themedCard(cornerRadius: 14)
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 540)
        #endif
        .background(themeManager.colors.windowBackground)
        .tint(themeManager.colors.accent)
    }

    @ViewBuilder
    private var aboutAppIcon: some View {
        #if os(macOS)
        if let bundled = NSImage(named: NSImage.Name("AboutAppIcon")) {
            Image(nsImage: bundled)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
        }
        #else
        Image("AboutAppIcon")
            .resizable()
            .aspectRatio(contentMode: .fill)
        #endif
    }

    @ViewBuilder
    private func aboutLinkButtons(meta: AppMetadataDTO, fullWidth: Bool) -> some View {
        if let webURL = URL(string: meta.website) {
            Link(destination: webURL) {
                Label("GitHub", systemImage: "safari")
                    .lineLimit(1)
            }
            .fixedSize(horizontal: !fullWidth, vertical: false)
            .buttonStyle(GlassPillButtonStyle(fullWidth: fullWidth))
        }
        if let issueURL = URL(string: meta.issueUrl) {
            Link(destination: issueURL) {
                Label("Сообщить о проблеме", systemImage: "exclamationmark.bubble")
                    .lineLimit(1)
            }
            .fixedSize(horizontal: !fullWidth, vertical: false)
            .buttonStyle(GlassPillButtonStyle(fullWidth: fullWidth))
        }
        if let licURL = URL(string: meta.licenseUrl) {
            Link(destination: licURL) {
                Label("Лицензия \(meta.licenseName)", systemImage: "doc.text")
                    .lineLimit(1)
            }
            .fixedSize(horizontal: !fullWidth, vertical: false)
            .buttonStyle(GlassPillButtonStyle(fullWidth: fullWidth))
        }
    }
}
