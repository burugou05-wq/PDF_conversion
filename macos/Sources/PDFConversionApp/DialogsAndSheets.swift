import PDFConversionCore
import SwiftUI

struct SavePresetSheet: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var presetName: String = ""

    private var trimmed: String {
        presetName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("現在の設定をプリセットとして保存")
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                Text("プリセット名")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextField("例：毎月の提出書類", text: $presetName)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: presetName) { _, newValue in
                        if newValue.count > ConversionPresetStore.maxNameLength {
                            presetName = String(newValue.prefix(ConversionPresetStore.maxNameLength))
                        }
                    }
                Text("1〜\(ConversionPresetStore.maxNameLength)文字（標準プリセットと同名は不可）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("キャンセル") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("保存") {
                    dismiss()
                    viewModel.saveNewPreset(name: trimmed)
                }
                .buttonStyle(.borderedProminent)
                .disabled(trimmed.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

struct UpdateSheet: View {
    @Bindable var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppConfig.appName)
                        .font(.headline)
                    Text("バージョン v\(AppConfig.version) (macOS Intel x86_64)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.isCheckingUpdate {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Divider()

            if let check = viewModel.updateCheck {
                if let release = check.release {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("新しいバージョン \(release.tagName) が利用可能です", systemImage: "arrow.down.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        Text("配布ファイル: \(release.dmgAssetName)（\(formatBytes(release.dmgSizeBytes))）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let published = release.publishedAt {
                            Text("公開日: \(published.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !release.notes.isEmpty {
                            ScrollView {
                                Text(release.notes)
                                    .font(.callout)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(maxHeight: 180)
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color(nsColor: .textBackgroundColor))
                            )
                        }
                        if let downloadStatus = viewModel.updateDownloadStatus {
                            Text(downloadStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if let error = check.errorMessage {
                    Label("確認できませんでした: \(error)", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Label("お使いのバージョンは最新です。", systemImage: "checkmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let checkedAt = check.checkedAt {
                    Text("最終確認: \(checkedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            } else {
                Text("GitHub Releases の最新バージョンを確認しています…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("再確認") {
                    Task { await viewModel.checkForUpdates(forceRefresh: true) }
                }
                .disabled(viewModel.isCheckingUpdate || viewModel.isDownloadingUpdate)

                Spacer()

                if let release = viewModel.updateCheck?.release {
                    Button("リリースページを開く") {
                        openURL(release.releasePageURL)
                    }
                    Button(viewModel.isDownloadingUpdate ? "ダウンロード中…" : "DMGをダウンロード") {
                        Task { await viewModel.downloadMacUpdate(release) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isDownloadingUpdate)
                } else {
                    Button("リリースページを開く") {
                        openURL(UpdateService.releasesPageURL)
                    }
                }

                Button("閉じる") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .task {
            if viewModel.updateCheck == nil {
                await viewModel.checkForUpdates(forceRefresh: false)
            }
        }
    }

    private func formatBytes(_ length: Int64) -> String {
        guard length > 0 else { return "サイズ不明" }
        if length < 1024 * 1024 {
            return String(format: "%.1f KB", Double(length) / 1024.0)
        }
        return String(format: "%.1f MB", Double(length) / (1024.0 * 1024.0))
    }
}
