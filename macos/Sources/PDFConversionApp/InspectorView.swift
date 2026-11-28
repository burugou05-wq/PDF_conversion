import PDFConversionCore
import SwiftUI

struct InspectorView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $viewModel.inspectorTab) {
                ForEach(InspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Divider()

            switch viewModel.inspectorTab {
            case .settings:
                SettingsInspectorTab(viewModel: viewModel)
            case .preview:
                PreviewInspectorTab(viewModel: viewModel)
            }
        }
    }
}

private struct SettingsInspectorTab: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        Form {
            Section("基本設定") {
                Picker("画質", selection: $viewModel.quality) {
                    ForEach(QualityMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .disabled(viewModel.isConverting)

                if viewModel.quality == .compact {
                    HStack {
                        Text("最大DPI")
                        Spacer()
                        TextField("150", value: $viewModel.compactDpi, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                            .disabled(viewModel.isConverting)
                        Stepper("", value: $viewModel.compactDpi, in: 36...600, step: 10)
                            .labelsHidden()
                            .disabled(viewModel.isConverting)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("JPEG品質")
                            Spacer()
                            Text("\(viewModel.jpegQuality)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(viewModel.jpegQuality) },
                                set: { viewModel.jpegQuality = Int($0.rounded()) }
                            ),
                            in: 1...100,
                            step: 1
                        )
                        .disabled(viewModel.isConverting)
                    }
                }

                Picker("用紙", selection: $viewModel.pageSize) {
                    ForEach(PaperSize.allCases) { paper in
                        Text(paper.displayName).tag(paper)
                    }
                }
                .disabled(viewModel.isConverting)

                if viewModel.pageSize == .custom {
                    HStack {
                        Text("幅 (mm)")
                        Spacer()
                        TextField("100", value: $viewModel.customPageWidthMm, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 84)
                            .disabled(viewModel.isConverting)
                    }
                    HStack {
                        Text("高さ (mm)")
                        Spacer()
                        TextField("148", value: $viewModel.customPageHeightMm, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 84)
                            .disabled(viewModel.isConverting)
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("余白 (mm)")
                        Text("0〜100 mm")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("0", value: $viewModel.marginMm, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 72)
                        .disabled(viewModel.isConverting)
                    Stepper("", value: $viewModel.marginMm, in: 0...100, step: 1)
                        .labelsHidden()
                        .disabled(viewModel.isConverting)
                }
            }

            Section("レイアウト") {
                Toggle("横長用紙へ自動回転", isOn: $viewModel.autoRotate)
                    .disabled(viewModel.isConverting)

                if viewModel.pageSize != .original {
                    Toggle("小さな画像を用紙いっぱいに拡大", isOn: $viewModel.fitToPage)
                        .disabled(viewModel.isConverting)

                    Picker("配置", selection: $viewModel.alignment) {
                        ForEach(PageAlignment.allCases) { align in
                            Text(align.displayName).tag(align)
                        }
                    }
                    .disabled(viewModel.isConverting)
                }

                Picker("透過部分の背景", selection: $viewModel.background) {
                    ForEach(TransparencyBackground.allCases) { bg in
                        Text(bg.displayName).tag(bg)
                    }
                }
                .disabled(viewModel.isConverting)
            }

            Section("PDF情報・しおり") {
                Toggle("ファイルごとにしおりを付ける", isOn: $viewModel.outline)
                    .disabled(viewModel.isConverting)

                TextField("タイトル", text: $viewModel.metadataTitle, prompt: Text("空欄なら書きません"))
                    .disabled(viewModel.isConverting)
                TextField("作成者", text: $viewModel.metadataAuthor)
                    .disabled(viewModel.isConverting)
                TextField("件名", text: $viewModel.metadataSubject)
                    .disabled(viewModel.isConverting)
                TextField("キーワード", text: $viewModel.metadataKeywords, prompt: Text("カンマ区切り"))
                    .disabled(viewModel.isConverting)
            }

            Section("詳細設定") {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("DPI不明時の既定値")
                        Text("1〜10000 dpi")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("96", value: $viewModel.defaultDpi, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 84)
                        .disabled(viewModel.isConverting)
                }

                if let dpiError = viewModel.dpiValidationError {
                    Text(dpiError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            if viewModel.pdfCount > 0 {
                Section {
                    Label(
                        "PDF \(viewModel.pdfCount) 件のページは、用紙・画質・配置を変更せず結合します。",
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct PreviewInspectorTab: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .quaternarySystemFill))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 1)
                        )

                    if let nsImage = viewModel.previewImage {
                        Image(nsImage: nsImage)
                            .resizable()
                            .scaledToFit()
                            .padding(10)
                    } else if viewModel.isLoadingPreview {
                        ProgressView()
                            .controlSize(.regular)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: viewModel.selectedSingleEntry?.isPdf == true ? "doc.richtext" : "photo")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(.secondary)
                            Text(viewModel.previewHint)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(20)
                    }
                }
                .frame(minHeight: 220, maxHeight: 300)

                if let entry = viewModel.selectedSingleEntry {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("詳細情報")
                            .font(.headline)

                        DetailMetadataCard(entry: entry, inspection: viewModel.previewInspection, errorText: viewModel.previewDetailsError)
                    }
                }
            }
            .padding(16)
        }
    }
}

private struct DetailMetadataCard: View {
    let entry: FileEntry
    let inspection: FileInspection?
    let errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MetadataRow(label: "ファイル名", value: entry.name)

            switch inspection {
            case let .image(info):
                let framesText = info.frameCount > 1
                    ? "\(info.width) × \(info.height) px（\(info.frameCount)フレーム）"
                    : "\(info.width) × \(info.height) px"
                MetadataRow(label: "寸法", value: framesText)
                MetadataRow(
                    label: "DPI",
                    value: "\(formatNumber(info.dpi.horizontal)) × \(formatNumber(info.dpi.vertical))（\(info.dpi.source)）"
                )
                MetadataRow(
                    label: "元寸法",
                    value: String(format: "%.1f × %.1f mm", info.physicalWidthMm, info.physicalHeightMm)
                )
                MetadataRow(label: "ICCプロファイル", value: info.iccProfile)
            case let .pdf(pdf):
                MetadataRow(label: "種別", value: "PDF（\(pdf.pageCount) ページ）")
                MetadataRow(label: "用紙寸法", value: String(format: "%.1f × %.1f mm", pdf.pageWidthMm, pdf.pageHeightMm))
                Text("ページをそのまま結合します（用紙・画質の設定は適用されません）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            case nil:
                if errorText == nil {
                    Text("画像情報を読み込み中…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        )
        .textSelection(.enabled)
    }

    private func formatNumber(_ value: Double) -> String {
        guard value.isFinite, value > 0 else { return "-" }
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.2f", value)
    }
}

private struct MetadataRow: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout)
                .monospacedDigit()
        }
    }
}
