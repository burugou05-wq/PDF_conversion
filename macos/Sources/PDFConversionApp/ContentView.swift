import PDFConversionCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var viewModel: AppViewModel
    @State private var isDropTargeted = false

    var body: some View {
        ZStack(alignment: .bottom) {
            mainWorkspace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))

            floatingBottomOverlays
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleExternalDrop(providers)
        }
        .overlay {
            if isDropTargeted && !viewModel.isConverting {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2.5)
                    .background(Color.accentColor.opacity(0.06).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .inspector(isPresented: $viewModel.inspectorVisible) {
            InspectorView(viewModel: viewModel)
                .inspectorColumnWidth(min: 310, ideal: 348, max: 430)
        }
        .searchable(text: $viewModel.searchQuery, placement: .toolbar, prompt: "ファイル名で検索")
        .navigationTitle(AppConfig.appName)
        .navigationSubtitle(viewModel.totalCount == 0 ? "準備完了" : viewModel.countBadgeText)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    viewModel.openFilePicker()
                } label: {
                    Label("ファイルを追加", systemImage: "plus")
                }
                .help("画像またはPDFファイルを追加 (⌘O)")
                .disabled(viewModel.isConverting)

                Button {
                    viewModel.openFolderPicker()
                } label: {
                    Label("フォルダーを追加", systemImage: "folder.badge.plus")
                }
                .help("フォルダー内の画像・PDFを追加 (⇧⌘O)")
                .disabled(viewModel.isConverting)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("追加時の並び順", selection: $viewModel.folderSortMode) {
                        ForEach(FolderSortMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                } label: {
                    Label("並び順: \(viewModel.folderSortMode.displayName)", systemImage: "arrow.up.arrow.down")
                }
                .help("フォルダーや複数ファイルを追加するときの並び順")
                .disabled(viewModel.isConverting)

                Menu {
                    Section("プリセットを適用") {
                        ForEach(viewModel.presets) { preset in
                            Button {
                                viewModel.applyPreset(preset)
                            } label: {
                                if viewModel.selectedPresetName == preset.name {
                                    Label(preset.displayName, systemImage: "checkmark")
                                } else {
                                    Text(preset.displayName)
                                }
                            }
                        }
                    }
                    Divider()
                    Button("現在の設定に名前を付けて保存…") {
                        viewModel.showSavePresetSheet = true
                    }
                    Button("選択したプリセットを上書き") {
                        viewModel.overwriteSelectedPreset()
                    }
                    .disabled(!viewModel.canOverwriteOrDeletePreset)
                    Button("選択したプリセットを削除", role: .destructive) {
                        viewModel.showPresetDeleteConfirmation = true
                    }
                    .disabled(!viewModel.canOverwriteOrDeletePreset)
                } label: {
                    Label(viewModel.selectedPreset?.name ?? "プリセット", systemImage: "slider.horizontal.3")
                }
                .help(viewModel.presetStatusText)
                .disabled(viewModel.isConverting)

                Picker("表示形式", selection: $viewModel.isGridView) {
                    Image(systemName: "list.bullet")
                        .tag(false)
                        .help("リスト表示")
                    Image(systemName: "square.grid.2x2")
                        .tag(true)
                        .help("グリッド表示")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(viewModel.isConverting)

                Button {
                    viewModel.showUpdateSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Text("v\(AppConfig.version)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "info.circle")
                            if viewModel.updateCheck?.release != nil {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 7, height: 7)
                                    .offset(x: 2, y: -2)
                            }
                        }
                    }
                }
                .help(viewModel.updateCheck?.release != nil ? "新しいバージョンがあります" : "バージョン情報とアップデート確認")

                Button {
                    viewModel.inspectorVisible.toggle()
                } label: {
                    Label("インスペクタ", systemImage: "sidebar.right")
                }
                .help("設定・プレビューインスペクタを表示/非表示")
            }
        }
        .sheet(isPresented: $viewModel.showSavePresetSheet) {
            SavePresetSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showUpdateSheet) {
            UpdateSheet(viewModel: viewModel)
        }
        .alert(viewModel.alertTitle, isPresented: $viewModel.showAlert) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage)
        }
        .confirmationDialog(
            "既存のPDFを上書きしますか？",
            isPresented: $viewModel.showOverwriteConfirmation,
            titleVisibility: .visible
        ) {
            Button("上書き", role: .destructive) {
                viewModel.startConversion(overwrite: true)
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text(viewModel.pendingOverwritePath ?? "")
        }
        .confirmationDialog(
            "プリセットを上書きしますか？",
            isPresented: $viewModel.showPresetOverwriteConfirmation,
            titleVisibility: .visible
        ) {
            Button("上書き", role: .destructive) {
                if let name = viewModel.pendingPresetNameToOverwrite {
                    viewModel.saveNewPreset(name: name, overwriteConfirmed: true)
                }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text(viewModel.pendingPresetNameToOverwrite ?? "")
        }
        .confirmationDialog(
            "プリセットを削除しますか？",
            isPresented: $viewModel.showPresetDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("削除", role: .destructive) {
                viewModel.deleteSelectedPreset()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("\(viewModel.selectedPreset?.name ?? "")\n現在の変換設定はそのまま残ります。")
        }
        .onChange(of: viewModel.selectedIDs) { _, _ in
            viewModel.selectionDidChange()
        }
    }

    @ViewBuilder
    private var mainWorkspace: some View {
        if viewModel.visibleItems.isEmpty {
            if viewModel.totalCount == 0 {
                ContentUnavailableView {
                    Label("画像やPDFを追加", systemImage: "photo.stack")
                } description: {
                    Text("JPEG / PNG / HEIC / AVIF / WebP / TIFF / GIF / BMP や既存PDFをここへドラッグ＆ドロップできます。")
                } actions: {
                    HStack(spacing: 12) {
                        Button("ファイルを追加…") {
                            viewModel.openFilePicker()
                        }
                        .buttonStyle(.glassProminent)

                        Button("フォルダーを追加…") {
                            viewModel.openFolderPicker()
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.bottom, 100)
            } else {
                ContentUnavailableView.search(text: viewModel.searchQuery)
                    .padding(.bottom, 100)
            }
        } else if viewModel.isGridView {
            GridCanvasView(viewModel: viewModel)
        } else {
            ListCanvasView(viewModel: viewModel)
        }
    }

    private var floatingBottomOverlays: some View {
        VStack(spacing: 10) {
            if !viewModel.selectedIDs.isEmpty {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 4) {
                        Text("\(viewModel.selectedIDs.count) 件選択中")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)

                        Divider()
                            .frame(height: 16)

                        Button {
                            viewModel.moveSelectionToBoundary(toTop: true)
                        } label: {
                            Image(systemName: "arrow.up.to.line")
                        }
                        .help("選択を先頭へ")
                        .disabled(viewModel.isConverting)

                        Button {
                            viewModel.moveSelection(direction: -1)
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .help("選択を1つ上へ")
                        .disabled(viewModel.isConverting)

                        Button {
                            viewModel.moveSelection(direction: 1)
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .help("選択を1つ下へ")
                        .disabled(viewModel.isConverting)

                        Button {
                            viewModel.moveSelectionToBoundary(toTop: false)
                        } label: {
                            Image(systemName: "arrow.down.to.line")
                        }
                        .help("選択を末尾へ")
                        .disabled(viewModel.isConverting)

                        Divider()
                            .frame(height: 16)

                        Button(role: .destructive) {
                            viewModel.removeSelected()
                        } label: {
                            Label("一覧から外す", systemImage: "trash")
                        }
                        .disabled(viewModel.isConverting)
                    }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            GlassEffectContainer(spacing: 12) {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Text("保存先")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)

                        TextField("出力するPDFのパス", text: $viewModel.outputPath)
                            .textFieldStyle(.roundedBorder)
                            .disabled(viewModel.isConverting)

                        Button("選択…") {
                            viewModel.openSavePanel()
                        }
                        .buttonStyle(.glass)
                        .disabled(viewModel.isConverting)

                        Toggle("完了後に開く", isOn: $viewModel.openAfter)
                            .toggleStyle(.checkbox)
                            .disabled(viewModel.isConverting)

                        if viewModel.isConverting {
                            Button("キャンセル", role: .cancel) {
                                viewModel.cancelConversion()
                            }
                            .buttonStyle(.glass)
                            .disabled(viewModel.isCancelling)
                        } else {
                            Button {
                                viewModel.startConversion(overwrite: false)
                            } label: {
                                Label("PDFに保存", systemImage: "arrow.down.doc")
                            }
                            .buttonStyle(.glassProminent)
                            .disabled(viewModel.totalCount == 0)
                        }
                    }

                    HStack(spacing: 12) {
                        Text(viewModel.statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer()

                        if viewModel.isConverting {
                            ProgressView(value: viewModel.conversionProgress, total: 100)
                                .frame(width: 180)
                                .controlSize(.small)
                            Text("\(Int(viewModel.conversionProgress))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else if viewModel.totalCount > 0 {
                            Button("すべて一覧から外す") {
                                viewModel.clearAll()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
        .animation(.snappy(duration: 0.22), value: viewModel.selectedIDs.isEmpty)
        .animation(.snappy(duration: 0.22), value: viewModel.isConverting)
    }

    private func handleExternalDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !viewModel.isConverting else { return false }
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        Task {
            var droppedURLs: [URL] = []
            for provider in fileProviders {
                if let url = await loadFileURL(from: provider) {
                    droppedURLs.append(url)
                }
            }
            if !droppedURLs.isEmpty {
                await MainActor.run {
                    viewModel.addURLs(droppedURLs)
                }
            }
        }
        return true
    }

    private func loadFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else if let url = item as? URL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

private struct ListCanvasView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        List(selection: $viewModel.selectedIDs) {
            ForEach(viewModel.visibleItems) { entry in
                HStack(spacing: 12) {
                    Image(systemName: entry.isPdf ? "doc.richtext" : "photo")
                        .font(.system(size: 16))
                        .foregroundStyle(entry.isPdf ? Color.red.opacity(0.85) : .secondary)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(entry.parentDirectory)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }

                    Spacer()

                    if entry.isPdf {
                        Text("PDF")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }

                    Text(entry.formattedSize)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 68, alignment: .trailing)
                }
                .padding(.vertical, 3)
                .tag(entry.id)
                .contextMenu {
                    ItemContextMenu(entry: entry, viewModel: viewModel)
                }
            }
            .onMove { source, destination in
                viewModel.moveVisibleItems(from: source, to: destination)
            }
            .onDelete { offsets in
                let ids = Set(offsets.compactMap { index in
                    viewModel.visibleItems.indices.contains(index) ? viewModel.visibleItems[index].id : nil
                })
                viewModel.selectedIDs = ids
                viewModel.removeSelected()
            }
            .moveDisabled(viewModel.isFiltered || viewModel.isConverting)
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: viewModel.selectedIDs.isEmpty ? 92 : 138)
        }
        .onDeleteCommand {
            viewModel.removeSelected()
        }
    }
}

private struct GridCanvasView: View {
    @Bindable var viewModel: AppViewModel
    @State private var draggedEntryID: String?

    private let columns = [
        GridItem(.adaptive(minimum: 152, maximum: 184), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(viewModel.visibleItems) { entry in
                    let isSelected = viewModel.selectedIDs.contains(entry.id)
                    let _ = viewModel.thumbnailRevision
                    GridTileView(
                        entry: entry,
                        thumbnail: viewModel.thumbnail(for: entry),
                        isSelected: isSelected
                    )
                    .onAppear {
                        viewModel.requestThumbnailIfNeeded(for: entry)
                    }
                    .onTapGesture {
                        viewModel.handleGridClick(entry: entry, modifiers: NSApp.currentEvent?.modifierFlags ?? [])
                    }
                    .contextMenu {
                        ItemContextMenu(entry: entry, viewModel: viewModel)
                    }
                    .onDrag {
                        guard !viewModel.isFiltered, !viewModel.isConverting else {
                            return NSItemProvider()
                        }
                        draggedEntryID = entry.id
                        return NSItemProvider(object: entry.id as NSString)
                    }
                    .onDrop(of: [.plainText], isTargeted: nil) { _ in
                        guard let sourceID = draggedEntryID, sourceID != entry.id else { return false }
                        viewModel.moveEntry(id: sourceID, before: entry.id)
                        draggedEntryID = nil
                        return true
                    }
                }
            }
            .padding(18)
            .padding(.bottom, viewModel.selectedIDs.isEmpty ? 96 : 142)
        }
        .focusable()
        .focusEffectDisabled()
        .onDeleteCommand {
            viewModel.removeSelected()
        }
    }
}

private struct GridTileView: View {
    let entry: FileEntry
    let thumbnail: NSImage?
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))

                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .padding(6)
                } else {
                    Image(systemName: entry.isPdf ? "doc.richtext" : "photo")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.secondary)
                }

                if entry.isPdf {
                    Text("PDF")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .padding(6)
                }
            }
            .frame(height: 112)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.45), lineWidth: isSelected ? 2.5 : 1)
            )
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.08) : .clear)
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(entry.formattedSize)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
        }
    }
}

private struct ItemContextMenu: View {
    let entry: FileEntry
    @Bindable var viewModel: AppViewModel

    var body: some View {
        Button("Finderで表示") {
            viewModel.revealInFinder(entry)
        }
        Button("パスをコピー") {
            viewModel.copyPaths(entry)
        }
        Button("サムネイルを再読み込み") {
            viewModel.reloadThumbnail(for: entry)
        }
        Divider()
        Button("これより上を外す") {
            viewModel.removeRelative(to: entry, above: true)
        }
        .disabled(viewModel.isConverting)
        Button("これより下を外す") {
            viewModel.removeRelative(to: entry, above: false)
        }
        .disabled(viewModel.isConverting)
        Button("一覧から外す", role: .destructive) {
            viewModel.removeEntry(entry)
        }
        .disabled(viewModel.isConverting)
    }
}
