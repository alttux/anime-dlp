import AppKit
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
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 84, height: 84)
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)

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
                            .padding(.top, 2)

                        Text("Разработчик: \(meta.developer)")
                            .font(.footnote)
                            .foregroundStyle(themeManager.colors.secondaryText)
                    }

                    // Links
                    HStack(spacing: 10) {
                        if let webURL = URL(string: meta.website) {
                            Link(destination: webURL) {
                                Label("GitHub", systemImage: "safari")
                            }
                            .buttonStyle(GlassPillButtonStyle())
                        }
                        if let issueURL = URL(string: meta.issueUrl) {
                            Link(destination: issueURL) {
                                Label("Сообщить о проблеме", systemImage: "exclamationmark.bubble")
                            }
                            .buttonStyle(GlassPillButtonStyle())
                        }
                        if let licURL = URL(string: meta.licenseUrl) {
                            Link(destination: licURL) {
                                Label("Лицензия \(meta.licenseName)", systemImage: "doc.text")
                            }
                            .buttonStyle(GlassPillButtonStyle())
                        }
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
        .frame(width: 520, height: 540)
        .background(themeManager.colors.windowBackground)
        .tint(themeManager.colors.accent)
    }
}
