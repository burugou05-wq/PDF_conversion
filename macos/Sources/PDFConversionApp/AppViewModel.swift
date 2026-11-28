import AppKit
import Foundation
import Observation
import PDFConversionCore
import SwiftUI
import UniformTypeIdentifiers

public enum InspectorTab: String, CaseIterable, Identifiable {
    case settings = "変換設定"
    case preview = "プレビューと情報"

    public var id: String { rawValue }
}

@MainActor
@Observable
final class AppViewModel {
    private let collection = FileCollection()
    private let presetStore = ConversionPresetStore()

    var visibleItems: [FileEntry] = []
    var totalCount: Int = 0
    var pdfCount: Int = 0
    var selectedIDs: Set<String> = []
    private var lastAnchorID: String?

    var searchQuery: String = "" {
        didSet {
            collection.searchQuery = searchQuery
            syncCollectionState()
        }
    }

    var folderSortMode: FolderSortMode = .name {
        didSet { saveSettings() }
    }
    var isGridView: Bool = false {
        didSet { saveSettings() }
    }
    var inspectorVisible: Bool = true {
        didSet { saveSettings() }
    }
    var inspectorTab: InspectorTab = .settings

    // Conversion settings
    var quality: QualityMode = .original { didSet { settingsChanged() } }
    var compactDpi: Int = 150 { didSet { settingsChanged() } }
    var jpegQuality: Int = 85 { didSet { settingsChanged() } }
    var pageSize: PaperSize = .original { didSet { settingsChanged() } }
    var customPageWidthMm: Double = 100 { didSet { settingsChanged() } }
    var customPageHeightMm: Double = 148 { didSet { settingsChanged() } }
    var marginMm: Double = 0 { didSet { settingsChanged() } }
    var autoRotate: Bool = true { didSet { settingsChanged() } }
    var fitToPage: Bool = false { didSet { settingsChanged() } }
    var alignment: PageAlignment = .center { didSet { settingsChanged() } }
    var background: TransparencyBackground = .white { didSet { settingsChanged() } }
    var outline: Bool = false { didSet { settingsChanged() } }
    var metadataTitle: String = ""
    var metadataAuthor: String = "" { didSet { saveSettings() } }
    var metadataSubject: String = ""
    var metadataKeywords: String = ""
    var defaultDpi: Double = 96 {
        didSet {
            settingsChanged()
            refreshPreviewDetailsOnly()
        }
    }
    var openAfter: Bool = false { didSet { settingsChanged() } }

    // Output & status
    var outputPath: String = ""
    var statusText: String = "画像やPDFを追加してください"
    var presetStatusText: String = "画質・用紙・配置などをまとめて切り替えられます。"
    var presets: [ConversionPreset] = []
    var selectedPresetName: String?

    // Conversion state
    var isConverting: Bool = false
    var isCancelling: Bool = false
    var conversionProgress: Double = 0
    private var conversionTask: Task<Void, Never>?

    // Thumbnails (LRU max 128)
    private let thumbnailCacheLimit = 128
    private var thumbnailCache: [String: NSImage] = [:]
    private var thumbnailOrder: [String] = []
    private var loadingThumbnails: Set<String> = []
    var thumbnailRevision: Int = 0

    // Preview & Inspection
    var previewImage: NSImage?
    var previewHint: String = "画像を選択するとプレビューを表示します"
    var previewInspection: FileInspection?
    var previewDetailsError: String?
    var isLoadingPreview: Bool = false
    private var previewGeneration: Int = 0

    // Alerts & Sheets
    var alertTitle: String = ""
    var alertMessage: String = ""
    var showAlert: Bool = false

    var showOverwriteConfirmation: Bool = false
    var pendingOverwritePath: String?

    var showSavePresetSheet: Bool = false
    var showPresetOverwriteConfirmation: Bool = false
    var pendingPresetNameToOverwrite: String?
    var showPresetDeleteConfirmation: Bool = false

    var showUpdateSheet: Bool = false
    var updateCheck: UpdateCheckResult?
    var isCheckingUpdate: Bool = false
    var isDownloadingUpdate: Bool = false
    var updateDownloadStatus: String?

    private var lastOutputDirectory: String = ""
    private var suppressSettingsSave = true

    init() {
        loadInitialState()
    }

    var isFiltered: Bool { collection.isFiltered }

    var selectedPreset: ConversionPreset? {
        guard let name = selectedPresetName else { return nil }
        return presets.first(where: { $0.name == name })
    }

    var canOverwriteOrDeletePreset: Bool {
        guard let preset = selectedPreset else { return false }
        return !preset.isBuiltIn && !isConverting
    }

    var dpiValidationError: String? {
        guard defaultDpi.isFinite, (1.0...10000.0).contains(defaultDpi) else {
            return "DPI不明時の既定値は1〜10000で指定してください"
        }
        return nil
    }

    var countBadgeText: String {
        if visibleItems.count == totalCount {
            return "\(totalCount) 件"
        }
        return "\(visibleItems.count) / \(totalCount) 件"
    }

    var selectedSingleEntry: FileEntry? {
        guard selectedIDs.count == 1, let id = selectedIDs.first else { return nil }
        return visibleItems.first(where: { $0.id == id }) ?? collection.items.first(where: { $0.id == id })
    }

    private func loadInitialState() {
        suppressSettingsSave = true
        let settings = AppSettings.load()
        applyPresetOptions(settings.conversion)
        metadataAuthor = settings.metadataAuthor
        folderSortMode = FolderSortMode(rawValue: settings.folderSortIndex) ?? .name
        isGridView = settings.gridView
        inspectorVisible = settings.inspectorVisible
        lastOutputDirectory = settings.lastOutputDirectory
        suppressSettingsSave = false

        do {
            try presetStore.load()
        } catch {
            presetStatusText = "保存したプリセットを読み込めませんでした。標準プリセットを使えます。"
            AppLogger.shared.warning("プリセット読み込み失敗: \(error.localizedDescription)")
        }
        presets = presetStore.all

        if !UpdateService.automaticCheckDisabled {
            Task {
                await checkForUpdates(forceRefresh: false)
            }
        }
        AppLogger.shared.info("アプリを起動しました (v\(AppConfig.version))")
    }

    private func settingsChanged() {
        saveSettings()
    }

    func saveSettings() {
        guard !suppressSettingsSave else { return }
        var settings = AppSettings()
        settings.conversion = currentPresetOptions()
        settings.metadataAuthor = metadataAuthor
        settings.folderSortIndex = folderSortMode.rawValue
        settings.gridView = isGridView
        settings.inspectorVisible = inspectorVisible
        if !outputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            settings.lastOutputDirectory = URL(fileURLWithPath: outputPath).deletingLastPathComponent().path
        } else {
            settings.lastOutputDirectory = lastOutputDirectory
        }
        settings.save()
    }

    private func currentPresetOptions() -> ConversionPresetOptions {
        ConversionPresetOptions(
            quality: quality.rawValue,
            pageSize: pageSize.rawValue,
            customPageWidthMm: customPageWidthMm,
            customPageHeightMm: customPageHeightMm,
            marginMm: marginMm,
            defaultDpi: defaultDpi,
            background: background.rawValue,
            autoRotate: autoRotate,
            fitToPage: fitToPage,
            alignment: alignment.rawValue,
            openAfter: openAfter,
            outline: outline,
            compactDpi: compactDpi,
            jpegQuality: jpegQuality
        )
    }

    private func applyPresetOptions(_ opt: ConversionPresetOptions) {
        let normalized = opt.normalized()
        quality = QualityMode(rawValue: normalized.quality) ?? .original
        pageSize = PaperSize(rawValue: normalized.pageSize) ?? .original
        customPageWidthMm = normalized.customPageWidthMm
        customPageHeightMm = normalized.customPageHeightMm
        marginMm = normalized.marginMm
        defaultDpi = normalized.defaultDpi
        background = TransparencyBackground(rawValue: normalized.background) ?? .white
        autoRotate = normalized.autoRotate
        fitToPage = normalized.fitToPage
        alignment = PageAlignment(rawValue: normalized.alignment) ?? .center
        openAfter = normalized.openAfter
        outline = normalized.outline
        compactDpi = normalized.compactDpi
        jpegQuality = normalized.jpegQuality
    }

    // MARK: - File Management

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        var allowed: [UTType] = [.jpeg, .png, .heic, .heif, .webP, .bmp, .gif, .tiff, .pdf]
        for ext in ["avif", "jfif", "jpe"] {
            if let ut = UTType(filenameExtension: ext) {
                allowed.append(ut)
            }
        }
        panel.allowedContentTypes = allowed
        panel.prompt = "追加"
        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func openFolderPicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "フォルダーを追加"
        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func openSavePanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        let currentURL = URL(fileURLWithPath: outputPath)
        if !outputPath.isEmpty {
            panel.directoryURL = currentURL.deletingLastPathComponent()
            panel.nameFieldStringValue = currentURL.deletingPathExtension().lastPathComponent
        } else {
            panel.nameFieldStringValue = "output"
        }
        if panel.runModal() == .OK, let url = panel.url {
            outputPath = url.path
            saveSettings()
        }
    }

    func addURLs(_ urls: [URL]) {
        guard !isConverting else { return }
        let added = collection.add(urls: urls, sortMode: folderSortMode)
        syncCollectionState()

        if outputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let first = collection.items.first {
            let dir: String
            if !lastOutputDirectory.isEmpty, FileManager.default.fileExists(atPath: lastOutputDirectory) {
                dir = lastOutputDirectory
            } else {
                dir = first.parentDirectory
            }
            outputPath = URL(fileURLWithPath: dir).appendingPathComponent("output.pdf").path
        }

        let duplicates = collection.lastDuplicateCount
        if added == 0 {
            statusText = duplicates > 0 ? "\(duplicates) 件はすでに一覧にあります" : "追加できるファイルがありません"
        } else {
            statusText = duplicates > 0 ? "\(added) 件追加しました（\(duplicates) 件は追加済み）" : "\(added) 件追加しました"
        }
        AppLogger.shared.info("ファイルを追加しました: \(added) 件（一覧 \(collection.items.count) 件）")
    }

    func selectAll() {
        selectedIDs = Set(visibleItems.map(\.id))
    }

    func handleGridClick(entry: FileEntry, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) {
            if selectedIDs.contains(entry.id) {
                selectedIDs.remove(entry.id)
            } else {
                selectedIDs.insert(entry.id)
            }
            lastAnchorID = entry.id
        } else if modifiers.contains(.shift),
                  let anchor = lastAnchorID,
                  let anchorIndex = visibleItems.firstIndex(where: { $0.id == anchor }),
                  let targetIndex = visibleItems.firstIndex(where: { $0.id == entry.id }) {
            let range = min(anchorIndex, targetIndex)...max(anchorIndex, targetIndex)
            selectedIDs = Set(visibleItems[range].map(\.id))
        } else {
            selectedIDs = [entry.id]
            lastAnchorID = entry.id
        }
        selectionDidChange()
    }

    func selectionDidChange() {
        previewGeneration += 1
        let gen = previewGeneration
        guard selectedIDs.count == 1, let entry = selectedSingleEntry else {
            previewImage = nil
            previewInspection = nil
            previewDetailsError = nil
            isLoadingPreview = false
            previewHint = selectedIDs.isEmpty
                ? "画像を選択するとプレビューを表示します"
                : "1件選択するとプレビューを表示します"
            return
        }
        loadPreviewAndInspection(for: entry, generation: gen)
    }

    func moveSelection(direction: Int) {
        guard !isConverting, !selectedIDs.isEmpty else { return }
        collection.move(ids: selectedIDs, direction: direction)
        syncCollectionState()
    }

    func moveSelectionToBoundary(toTop: Bool) {
        guard !isConverting, !selectedIDs.isEmpty else { return }
        collection.moveToBoundary(ids: selectedIDs, toTop: toTop)
        syncCollectionState()
    }

    func moveVisibleItems(from source: IndexSet, to destination: Int) {
        guard !isConverting, !isFiltered else { return }
        collection.moveFromVisibleOffsets(source: source, destination: destination)
        syncCollectionState()
    }

    func moveEntry(id sourceID: String, before targetID: String) {
        guard !isConverting, !isFiltered, sourceID != targetID else { return }
        let movingIDs = selectedIDs.contains(sourceID) ? selectedIDs : [sourceID]
        guard let targetIndex = collection.items.firstIndex(where: { $0.id == targetID }) else { return }
        let remaining = collection.items.filter { !movingIDs.contains($0.id) }
        guard let adjustedTarget = remaining.firstIndex(where: { $0.id == targetID }) else {
            collection.move(ids: movingIDs, toTargetIndex: targetIndex)
            syncCollectionState()
            return
        }
        collection.move(ids: movingIDs, toTargetIndex: adjustedTarget)
        syncCollectionState()
    }

    func removeSelected() {
        guard !isConverting, !selectedIDs.isEmpty else { return }
        collection.remove(ids: selectedIDs)
        selectedIDs.removeAll()
        pruneThumbnailCache()
        syncCollectionState()
        selectionDidChange()
    }

    func removeEntry(_ entry: FileEntry) {
        guard !isConverting else { return }
        let targets = selectedIDs.contains(entry.id) ? selectedIDs : [entry.id]
        collection.remove(ids: targets)
        selectedIDs.subtract(targets)
        pruneThumbnailCache()
        syncCollectionState()
        selectionDidChange()
    }

    func removeRelative(to anchor: FileEntry, above: Bool) {
        guard !isConverting else { return }
        collection.removeRelative(to: anchor.id, above: above)
        let validIDs = Set(collection.items.map(\.id))
        selectedIDs = selectedIDs.intersection(validIDs)
        pruneThumbnailCache()
        syncCollectionState()
        selectionDidChange()
    }

    func clearAll() {
        guard !isConverting, !collection.items.isEmpty else { return }
        collection.clear()
        selectedIDs.removeAll()
        thumbnailCache.removeAll()
        thumbnailOrder.removeAll()
        thumbnailRevision += 1
        syncCollectionState()
        selectionDidChange()
        statusText = "一覧をクリアしました"
    }

    private func syncCollectionState() {
        visibleItems = collection.visibleItems
        totalCount = collection.items.count
        pdfCount = collection.items.filter(\.isPdf).count
    }

    // MARK: - Thumbnails (LRU 128)

    func thumbnail(for entry: FileEntry) -> NSImage? {
        thumbnailCache[entry.id]
    }

    func requestThumbnailIfNeeded(for entry: FileEntry) {
        if thumbnailCache[entry.id] != nil || loadingThumbnails.contains(entry.id) {
            return
        }
        loadingThumbnails.insert(entry.id)
        let url = entry.url
        let id = entry.id
        Task.detached(priority: .utility) { [weak self] in
            let image = ImageInspectionEngine.makeThumbnail(at: url, maxPixelSize: 320)
            await MainActor.run {
                guard let self else { return }
                self.loadingThumbnails.remove(id)
                guard let image else { return }
                self.storeThumbnail(image, for: id)
            }
        }
    }

    func reloadThumbnail(for entry: FileEntry) {
        let targets = selectedIDs.contains(entry.id) ? selectedIDs : [entry.id]
        for id in targets {
            thumbnailCache.removeValue(forKey: id)
            thumbnailOrder.removeAll { $0 == id }
        }
        thumbnailRevision += 1
        for item in visibleItems where targets.contains(item.id) {
            requestThumbnailIfNeeded(for: item)
        }
    }

    private func storeThumbnail(_ image: NSImage, for id: String) {
        thumbnailCache[id] = image
        thumbnailOrder.removeAll { $0 == id }
        thumbnailOrder.insert(id, at: 0)
        while thumbnailOrder.count > thumbnailCacheLimit {
            let evicted = thumbnailOrder.removeLast()
            thumbnailCache.removeValue(forKey: evicted)
        }
        thumbnailRevision += 1
    }

    private func pruneThumbnailCache() {
        let valid = Set(collection.items.map(\.id))
        thumbnailOrder.removeAll { !valid.contains($0) }
        for key in thumbnailCache.keys where !valid.contains(key) {
            thumbnailCache.removeValue(forKey: key)
        }
        thumbnailRevision += 1
    }

    // MARK: - Preview & Inspection

    private func loadPreviewAndInspection(for entry: FileEntry, generation: Int) {
        isLoadingPreview = true
        previewImage = nil
        previewInspection = nil
        previewDetailsError = dpiValidationError
        previewHint = "プレビューを読み込み中…"

        let url = entry.url
        let safeDefaultDpi = (defaultDpi.isFinite && (1.0...10000.0).contains(defaultDpi))
            ? defaultDpi
            : ConversionOptions.defaultDPI

        Task.detached(priority: .userInitiated) { [weak self] in
            let preview = ImageInspectionEngine.makeThumbnail(at: url, maxPixelSize: 800)
            let inspectionResult: Result<FileInspection, Error>
            do {
                inspectionResult = .success(try ImageInspectionEngine.inspectFile(at: url, defaultDpi: safeDefaultDpi))
            } catch {
                inspectionResult = .failure(error)
            }

            await MainActor.run {
                guard let self, self.previewGeneration == generation else { return }
                self.isLoadingPreview = false
                if let preview {
                    self.previewImage = preview
                    self.previewHint = ""
                } else {
                    self.previewImage = nil
                    self.previewHint = entry.isPdf ? "PDFのプレビューを表示できません" : "この形式のプレビューを表示できません"
                }
                switch inspectionResult {
                case let .success(info):
                    self.previewInspection = info
                case let .failure(error):
                    self.previewDetailsError = self.dpiValidationError ?? "画像情報を取得できません: \(error.localizedDescription)"
                }
            }
        }
    }

    private func refreshPreviewDetailsOnly() {
        guard selectedIDs.count == 1, let entry = selectedSingleEntry else { return }
        let gen = previewGeneration
        let url = entry.url
        let safeDefaultDpi = (defaultDpi.isFinite && (1.0...10000.0).contains(defaultDpi))
            ? defaultDpi
            : ConversionOptions.defaultDPI
        previewDetailsError = dpiValidationError
        Task.detached(priority: .utility) { [weak self] in
            let inspection = try? ImageInspectionEngine.inspectFile(at: url, defaultDpi: safeDefaultDpi)
            await MainActor.run {
                guard let self, self.previewGeneration == gen else { return }
                if let inspection {
                    self.previewInspection = inspection
                }
            }
        }
    }

    // MARK: - Context Actions

    func revealInFinder(_ entry: FileEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }

    func copyPaths(_ entry: FileEntry) {
        let targets = selectedIDs.contains(entry.id)
            ? collection.items.filter { selectedIDs.contains($0.id) }.map(\.url.path)
            : [entry.url.path]
        guard !targets.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(targets.joined(separator: "\n"), forType: .string)
        statusText = targets.count == 1 ? "パスをコピーしました" : "\(targets.count) 件のパスをコピーしました"
    }

    // MARK: - Presets

    func applyPreset(_ preset: ConversionPreset) {
        guard !isConverting else { return }
        selectedPresetName = preset.name
        suppressSettingsSave = true
        applyPresetOptions(preset.options)
        suppressSettingsSave = false
        saveSettings()
        presetStatusText = "「\(preset.name)」を適用しました。各設定は変更できます。"
    }

    func saveNewPreset(name rawName: String, overwriteConfirmed: Bool = false) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let validationError = validateInputsForPreset() {
            presetStatusText = validationError
            return
        }
        let existing = presetStore.all.first { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
        if let existing, !existing.isBuiltIn, !overwriteConfirmed {
            pendingPresetNameToOverwrite = trimmed
            showPresetOverwriteConfirmation = true
            return
        }
        do {
            let saved = try presetStore.save(name: trimmed, options: currentPresetOptions().normalized(), overwrite: existing != nil && !(existing?.isBuiltIn ?? true))
            presets = presetStore.all
            selectedPresetName = saved.name
            presetStatusText = "「\(saved.name)」を保存しました。次回起動後も使えます。"
        } catch {
            presentError(title: "プリセットを変更できません", message: error.localizedDescription)
        }
    }

    func overwriteSelectedPreset() {
        NSApp.keyWindow?.makeFirstResponder(nil)
        guard let preset = selectedPreset, !preset.isBuiltIn else { return }
        if let validationError = validateInputsForPreset() {
            presetStatusText = validationError
            return
        }
        do {
            try presetStore.save(name: preset.name, options: currentPresetOptions().normalized(), overwrite: true)
            presets = presetStore.all
            selectedPresetName = preset.name
            presetStatusText = "「\(preset.name)」を現在の設定で上書きしました。"
        } catch {
            presentError(title: "プリセットを変更できません", message: error.localizedDescription)
        }
    }

    func deleteSelectedPreset() {
        guard let preset = selectedPreset, !preset.isBuiltIn else { return }
        do {
            try presetStore.delete(name: preset.name)
            presets = presetStore.all
            selectedPresetName = nil
            presetStatusText = "「\(preset.name)」を削除しました。"
        } catch {
            presentError(title: "プリセットを変更できません", message: error.localizedDescription)
        }
    }

    private func validateInputsForPreset() -> String? {
        if let dpiError = dpiValidationError { return dpiError }
        do {
            try buildConversionOptions().validate()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Conversion

    func startConversion(overwrite: Bool = false) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        guard !isConverting else { return }
        guard !collection.items.isEmpty else {
            presentError(title: "ファイルがありません", message: "先に画像やPDFを追加してください。")
            return
        }
        let trimmedOutput = outputPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedOutput.isEmpty else {
            presentError(title: "保存先がありません", message: "PDFの保存先を指定してください。")
            return
        }
        let expanded = (trimmedOutput as NSString).expandingTildeInPath
        let outputURL = URL(fileURLWithPath: expanded).standardizedFileURL
        guard outputURL.pathExtension.lowercased() == "pdf" else {
            presentError(title: "保存先を確認してください", message: "保存先の拡張子は .pdf にしてください。")
            return
        }

        if !overwrite && FileManager.default.fileExists(atPath: outputURL.path) {
            pendingOverwritePath = outputURL.path
            showOverwriteConfirmation = true
            return
        }

        let options = buildConversionOptions()
        do {
            try options.validate()
        } catch {
            presentError(title: "設定を確認してください", message: error.localizedDescription)
            return
        }

        saveSettings()
        let inputURLs = collection.items.map(\.url)
        let shouldOpenAfter = openAfter

        isConverting = true
        isCancelling = false
        conversionProgress = 0
        statusText = "変換を開始しています…"

        let startTime = Date()
        AppLogger.shared.info("変換を開始します: \(inputURLs.count) 件 → \(outputURL.path)")

        let box = WeakRef(self)
        let task = Task.detached(priority: .userInitiated) {
            do {
                let result = try PDFConversionEngine.convertToPDF(
                    inputURLs: inputURLs,
                    outputURL: outputURL,
                    options: options,
                    overwrite: overwrite,
                    isCancelled: { Task.isCancelled },
                    onProgress: { percent in
                        Task { @MainActor in
                            guard let vm = box.value, vm.isConverting else { return }
                            vm.conversionProgress = Double(percent)
                            if !vm.isCancelling {
                                vm.statusText = "変換中… \(percent)%"
                            }
                        }
                    }
                )
                let elapsed = Date().timeIntervalSince(startTime)
                await MainActor.run {
                    guard let vm = box.value else { return }
                    vm.isConverting = false
                    vm.isCancelling = false
                    vm.conversionProgress = 100
                    vm.statusText = "完了: \(result.pageCount) ページ / \(Self.formatBytes(result.outputSizeBytes)) を保存しました"
                    AppLogger.shared.info(
                        String(format: "変換が完了しました: %d ページ → %@ (%.1f 秒, スキップ %d 件)",
                               result.pageCount, result.outputURL.path, elapsed, result.skipped.count)
                    )
                    if !result.skipped.isEmpty {
                        var lines = result.skipped.prefix(10).map { "\($0.url.lastPathComponent): \($0.reason)" }
                        if result.skipped.count > 10 {
                            lines.append("ほか \(result.skipped.count - 10) 件")
                        }
                        vm.presentError(
                            title: "一部のファイルをスキップしました",
                            message: "\(result.pageCount) ページを保存しました。\n\n" + lines.joined(separator: "\n")
                        )
                    }
                    if shouldOpenAfter {
                        NSWorkspace.shared.open(result.outputURL)
                    }
                }
            } catch ConversionError.cancelled {
                await MainActor.run {
                    guard let vm = box.value else { return }
                    vm.isConverting = false
                    vm.isCancelling = false
                    vm.statusText = "変換をキャンセルしました"
                    AppLogger.shared.info("変換をキャンセルしました")
                }
            } catch {
                await MainActor.run {
                    guard let vm = box.value else { return }
                    vm.isConverting = false
                    vm.isCancelling = false
                    vm.statusText = "変換に失敗しました"
                    AppLogger.shared.error("変換に失敗しました", error: error)
                    vm.presentError(title: "変換に失敗しました", message: error.localizedDescription)
                }
            }
        }
        conversionTask = task
    }

    func cancelConversion() {
        guard isConverting, !isCancelling else { return }
        isCancelling = true
        statusText = "キャンセル中… 処理の終了を待っています"
        conversionTask?.cancel()
    }

    private func buildConversionOptions() -> ConversionOptions {
        ConversionOptions(
            quality: quality,
            pageSize: pageSize,
            customPageWidthMm: customPageWidthMm,
            customPageHeightMm: customPageHeightMm,
            marginMm: marginMm,
            background: background,
            autoRotate: autoRotate,
            compactDpi: compactDpi,
            jpegQuality: jpegQuality,
            defaultDpi: defaultDpi,
            fitToPage: fitToPage,
            alignment: alignment,
            metadata: PDFMetadataOptions(
                title: metadataTitle,
                author: metadataAuthor,
                subject: metadataSubject,
                keywords: metadataKeywords
            ),
            outline: outline
        )
    }

    // MARK: - Updates

    func checkForUpdates(forceRefresh: Bool) async {
        isCheckingUpdate = true
        let result = await UpdateService.checkLatest(forceRefresh: forceRefresh)
        updateCheck = result
        isCheckingUpdate = false
    }

    func downloadMacUpdate(_ release: UpdateReleaseInfo) async {
        guard !isDownloadingUpdate else { return }
        isDownloadingUpdate = true
        updateDownloadStatus = "\(release.dmgAssetName) をダウンロード中…"
        do {
            let savedURL = try await UpdateService.downloadMacDmg(release: release)
            updateDownloadStatus = "ダウンロード完了: \(savedURL.lastPathComponent)"
            NSWorkspace.shared.activateFileViewerSelecting([savedURL])
        } catch {
            updateDownloadStatus = "ダウンロード失敗: \(error.localizedDescription)"
        }
        isDownloadingUpdate = false
    }

    private func presentError(title: String, message: String) {
        alertTitle = title
        alertMessage = message
        showAlert = true
    }

    private static func formatBytes(_ length: Int64) -> String {
        if length < 1024 { return "\(length) B" }
        if length < 1024 * 1024 {
            return String(format: "%.1f KB", Double(length) / 1024.0).replacingOccurrences(of: ".0 KB", with: " KB")
        }
        return String(format: "%.1f MB", Double(length) / (1024.0 * 1024.0)).replacingOccurrences(of: ".0 MB", with: " MB")
    }
}

private final class WeakRef<T: AnyObject>: @unchecked Sendable {
    weak var value: T?
    init(_ value: T) { self.value = value }
}
