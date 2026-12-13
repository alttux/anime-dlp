#if os(macOS)
import AppKit
#endif
import SwiftUI

struct DownloadFileRowState: Identifiable {
    var id: String { filename }
    let filename: String
    let filepath: String
    var fraction: Double = 0.0
    var statusText: String = "Подготовка…"
    var isDone: Bool = false
    var errorMessage: String?
}

struct DownloadPageView: View {
    let item: AnimeItem
    let translationId: String
    let episodes: [Int]
    let downloadDir: String

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager

    @State private var summaryText: String = ""
    @State private var fileRows: [DownloadFileRowState] = []
    @State private var isCancelling: Bool = false
    @State private var isFinished: Bool = false
    @State private var doneTitle: String = "Готово!"
    @State private var doneDescription: String = ""
    @State private var hasWarning: Bool = false
    @State private var downloadedPaths: [String] = []
    @State private var sessionId: Int?
    @State private var workerTask: Task<Void, Never>?

    var body: some View {
        Group {
            if isFinished {
                finishedView
            } else {
                progressListView
            }
        }
        .navigationTitle("Скачивание")
        .background(themeManager.colors.viewBackground.ignoresSafeArea())
        .toolbar {
            if !isFinished {
                ToolbarItem(placement: .primaryAction) {
                    Button(role: .destructive) {
                        cancelDownload()
                    } label: {
                        Text(isCancelling ? "Отмена…" : "Отменить")
                            .foregroundStyle(.red)
                    }
                    .disabled(isCancelling)
                }
            }
        }
        .onAppear {
            guard sessionId == nil else { return }
            summaryText = "Скачивание 0 из \(episodes.count)"
            startDownload()
        }
        .onDisappear {
            if !isFinished, let sid = sessionId {
                Task { await PythonBridge.shared.cancelBatchDownload(sessionId: sid) }
            }
            workerTask?.cancel()
        }
    }

    private var progressListView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(summaryText)
                    .font(.headline)
                    .foregroundStyle(themeManager.colors.primaryText)

                if !fileRows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(fileRows.enumerated()), id: \.element.id) { idx, row in
                            fileRowView(row)
                            if idx < fileRows.count - 1 {
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                    .themedCard(cornerRadius: 14)
                } else {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Получение ссылок на скачивание…")
                            .foregroundStyle(themeManager.colors.secondaryText)
                    }
                    .padding(.vertical, 20)
                }
            }
            .padding(22)
        }
    }

    private func fileRowView(_ row: DownloadFileRowState) -> some View {
        HStack(spacing: 12) {
            Text(row.filename)
                .font(.body.weight(.medium))
                .foregroundStyle(themeManager.colors.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            if let err = row.errorMessage {
                Text("Ошибка: \(err)")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .help(err)
            } else if row.isDone {
                Text("Готово")
                    .font(.callout)
                    .foregroundStyle(themeManager.colors.secondaryText)

                #if os(macOS)
                Button {
                    openFile(at: row.filepath)
                } label: {
                    Image(systemName: "play.rectangle")
                }
                .buttonStyle(.glass)
                .help("Открыть")

                Button {
                    revealInFinder(at: row.filepath)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.glass)
                .help("Показать в папке")
                #else
                ShareLink(item: URL(fileURLWithPath: row.filepath)) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.glass)
                #endif

                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Text(row.statusText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(themeManager.colors.secondaryText)

                ProgressView(value: min(max(row.fraction, 0.0), 1.0))
                    .frame(width: 170)
                    .tint(themeManager.colors.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var finishedView: some View {
        VStack(spacing: 18) {
            Image(systemName: hasWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 62))
                .foregroundStyle(hasWarning ? Color.orange : Color.green)

            Text(doneTitle)
                .font(.title.weight(.bold))
                .foregroundStyle(themeManager.colors.primaryText)

            Text(doneDescription)
                .font(.body)
                .foregroundStyle(themeManager.colors.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)

            HStack(spacing: 12) {
                #if os(macOS)
                if downloadedPaths.count == 1, let single = downloadedPaths.first {
                    Button {
                        openFile(at: single)
                    } label: {
                        Label("Открыть", systemImage: "play.fill")
                    }
                    .buttonStyle(SuggestedPillButtonStyle())

                    Button {
                        revealInFinder(at: single)
                    } label: {
                        Label("Показать в папке", systemImage: "folder")
                    }
                    .buttonStyle(GlassPillButtonStyle())
                } else if !downloadedPaths.isEmpty {
                    Button {
                        openFile(at: downloadDir)
                    } label: {
                        Label("Открыть папку", systemImage: "folder.fill")
                    }
                    .buttonStyle(SuggestedPillButtonStyle())
                }
                #else
                if downloadedPaths.count == 1, let single = downloadedPaths.first {
                    ShareLink(item: URL(fileURLWithPath: single)) {
                        Label("Поделиться / Сохранить", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SuggestedPillButtonStyle())
                } else if !downloadedPaths.isEmpty {
                    Text("Файлы сохранены в приложении «Файлы» → Anime DLP")
                        .font(.callout)
                        .foregroundStyle(themeManager.colors.secondaryText)
                        .multilineTextAlignment(.center)
                }
                #endif
            }
            .padding(.top, 6)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Actions

    private func startDownload() {
        workerTask = Task {
            do {
                let sid = try await PythonBridge.shared.startBatchDownload(
                    rawItemJson: item.rawItemJson,
                    translationId: translationId,
                    episodes: episodes,
                    downloadDir: downloadDir
                )
                self.sessionId = sid
                while !Task.isCancelled && !self.isFinished {
                    let events = try await PythonBridge.shared.pollDownloadEvents(sessionId: sid)
                    for ev in events {
                        handleDownloadEvent(ev)
                    }
                }
            } catch {
                appState.showToast("Ошибка скачивания: \(error.localizedDescription)")
            }
        }
    }

    @MainActor
    private func handleDownloadEvent(_ ev: DownloadEventDTO) {
        switch ev.type {
        case "start":
            guard let filename = ev.filename, let filepath = ev.filepath else { return }
            let idx = ev.index ?? 1
            let total = ev.total ?? episodes.count
            summaryText = "Скачивание \(idx) из \(total): \(filename)"
            if !fileRows.contains(where: { $0.filename == filename }) {
                fileRows.append(DownloadFileRowState(filename: filename, filepath: filepath))
            }

        case "progress":
            guard let filename = ev.filename,
                  let rowIdx = fileRows.firstIndex(where: { $0.filename == filename }) else { return }
            fileRows[rowIdx].fraction = ev.fraction ?? 0.0
            if let st = ev.statusText, !st.isEmpty {
                fileRows[rowIdx].statusText = st
            }

        case "done":
            guard let filename = ev.filename,
                  let rowIdx = fileRows.firstIndex(where: { $0.filename == filename }) else { return }
            fileRows[rowIdx].isDone = true
            fileRows[rowIdx].fraction = 1.0
            if let fp = ev.filepath, !downloadedPaths.contains(fp) {
                downloadedPaths.append(fp)
            }

        case "error":
            guard let filename = ev.filename else { return }
            let msg = ev.message ?? "Неизвестная ошибка"
            if let rowIdx = fileRows.firstIndex(where: { $0.filename == filename }) {
                fileRows[rowIdx].errorMessage = msg
            }
            appState.showToast("Ошибка скачивания \(filename): \(msg)")

        case "all_done":
            if let topErr = ev.topError, !topErr.isEmpty {
                appState.showToast("Ошибка: \(topErr)")
            }
            doneTitle = ev.title ?? "Готово!"
            doneDescription = ev.description ?? ""
            hasWarning = (ev.cancelled == true) || (ev.hasFailures == true)
            if let paths = ev.donePaths, !paths.isEmpty {
                downloadedPaths = paths
            }
            isFinished = true

        default:
            break
        }
    }

    private func cancelDownload() {
        guard let sid = sessionId, !isCancelling else { return }
        isCancelling = true
        summaryText = "Отмена…"
        Task {
            await PythonBridge.shared.cancelBatchDownload(sessionId: sid)
        }
    }

    #if os(macOS)
    private func openFile(at path: String) {
        let url = URL(fileURLWithPath: path)
        if !NSWorkspace.shared.open(url) {
            appState.showToast("Не удалось открыть: \(url.lastPathComponent)")
        }
    }

    private func revealInFinder(at path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
    #endif
}
