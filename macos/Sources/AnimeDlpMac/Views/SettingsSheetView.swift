import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsSheetView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Настройки")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(themeManager.colors.primaryText)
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
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // 1. Внешний вид
                    settingsSection(
                        title: "Внешний вид",
                        subtitle: "Оформление интерфейса и цветовые схемы"
                    ) {
                        HStack {
                            Text("Тема оформления")
                                .font(.body.weight(.medium))
                                .foregroundStyle(themeManager.colors.primaryText)
                            Spacer()
                            Picker(
                                "",
                                selection: Binding(
                                    get: { themeManager.theme },
                                    set: { appState.updateTheme($0) }
                                )
                            ) {
                                ForEach(AppThemeOption.allCases) { option in
                                    Text(option.displayName).tag(option)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 190)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().padding(.leading, 16)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Цветовая палитра")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(themeManager.colors.primaryText)
                                Text("Каждая палитра адаптируется под светлый и тёмный режимы")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.colors.secondaryText)
                            }
                            Spacer()
                            Picker(
                                "",
                                selection: Binding(
                                    get: { themeManager.palette },
                                    set: { appState.updatePalette($0) }
                                )
                            ) {
                                ForEach(AppPaletteOption.allCases) { option in
                                    Text(option.displayName).tag(option)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 190)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }

                    // 2. Загрузки
                    settingsSection(
                        title: "Загрузки",
                        subtitle: "Параметры сохранения видеофайлов"
                    ) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Папка для скачивания")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(themeManager.colors.primaryText)
                                Text(appState.downloadDir)
                                    .font(.caption)
                                    .foregroundStyle(themeManager.colors.secondaryText)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button {
                                chooseDownloadFolder()
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.glass)
                            .help("Выбрать папку")

                            Button {
                                appState.resetDownloadDirToDefault()
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                            }
                            .buttonStyle(.glass)
                            .help("Сбросить по умолчанию")
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().padding(.leading, 16)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Спрашивать папку каждый раз")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(themeManager.colors.primaryText)
                                Text("Запрашивать папку перед каждым скачиванием серии или сезона")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.colors.secondaryText)
                            }
                            Spacer()
                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { appState.settings.askDownloadFolder },
                                    set: { appState.updateAskDownloadFolder($0) }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(themeManager.colors.accent)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }

                    // 3. Резервное копирование
                    settingsSection(
                        title: "Резервное копирование",
                        subtitle: "Экспорт и импорт настроек, избранного и истории"
                    ) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Экспорт настроек и данных")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(themeManager.colors.primaryText)
                                Text("Сохранить настройки, избранное по статусам и историю в файл")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.colors.secondaryText)
                            }
                            Spacer()
                            Button {
                                exportBackupFile()
                            } label: {
                                Label("Экспорт…", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(GlassPillButtonStyle())
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().padding(.leading, 16)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Импорт настроек и данных")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(themeManager.colors.primaryText)
                                Text("Восстановить настройки, избранное и историю из файла")
                                    .font(.caption)
                                    .foregroundStyle(themeManager.colors.secondaryText)
                            }
                            Spacer()
                            Button {
                                importBackupFile()
                            } label: {
                                Label("Импорт…", systemImage: "square.and.arrow.down")
                            }
                            .buttonStyle(GlassPillButtonStyle())
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
            }
        }
        .frame(width: 600, height: 540)
        .background(themeManager.colors.windowBackground)
        .tint(themeManager.colors.accent)
    }

    private func settingsSection<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .foregroundStyle(themeManager.colors.primaryText)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(themeManager.colors.secondaryText)
                .padding(.bottom, 4)
            VStack(spacing: 0) {
                content()
            }
            .themedCard(cornerRadius: 14)
        }
    }

    private func chooseDownloadFolder() {
        let panel = NSOpenPanel()
        panel.title = "Выберите папку для скачивания"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: appState.downloadDir)
        if panel.runModal() == .OK, let url = panel.url {
            appState.updateDownloadDir(url.path)
            appState.showToast("Папка загрузки: \(url.path)")
        }
    }

    private func exportBackupFile() {
        let panel = NSSavePanel()
        panel.title = "Экспорт настроек и данных"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd"
        let dateStr = formatter.string(from: Date())
        panel.nameFieldStringValue = "anime-dlp-backup-\(dateStr).json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    try await PythonBridge.shared.exportBackup(filepath: url.path)
                    appState.showToast("Данные успешно экспортированы в \(url.lastPathComponent)")
                } catch {
                    appState.showToast("Ошибка экспорта: \(error.localizedDescription)")
                }
            }
        }
    }

    private func importBackupFile() {
        let panel = NSOpenPanel()
        panel.title = "Импорт настроек и данных"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    let res = try await PythonBridge.shared.importBackup(filepath: url.path)
                    if res.ok {
                        appState.applyImportedSettings(res.settings)
                        appState.showToast("Настройки и данные успешно импортированы")
                    } else {
                        appState.showToast("Ошибка: не удалось прочитать файл резервной копии")
                    }
                } catch {
                    appState.showToast("Ошибка импорта: \(error.localizedDescription)")
                }
            }
        }
    }
}
