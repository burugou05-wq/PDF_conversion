import AppKit
import PDFConversionCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onOpenFiles: (([URL]) -> Void)?
    var onWillTerminate: (() -> Void)?
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if !pendingURLs.isEmpty, let onOpenFiles {
            let urls = pendingURLs
            pendingURLs.removeAll()
            onOpenFiles(urls)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let onOpenFiles {
            onOpenFiles(urls)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        onWillTerminate?()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct PDFConversionMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup(AppConfig.appName) {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 880, minHeight: 580)
                .onAppear {
                    appDelegate.onOpenFiles = { urls in
                        viewModel.addURLs(urls)
                    }
                    appDelegate.onWillTerminate = {
                        viewModel.saveSettings()
                    }
                }
        }
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 1240, height: 820)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("このアプリについて / アップデート確認…") {
                    viewModel.showUpdateSheet = true
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("ファイルを追加…") {
                    viewModel.openFilePicker()
                }
                .keyboardShortcut("o", modifiers: [.command])
                .disabled(viewModel.isConverting)

                Button("フォルダーを追加…") {
                    viewModel.openFolderPicker()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(viewModel.isConverting)

                Divider()

                Button("PDFに保存…") {
                    viewModel.startConversion(overwrite: false)
                }
                .keyboardShortcut("s", modifiers: [.command])
                .disabled(viewModel.isConverting || viewModel.totalCount == 0)
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("選択をすべて") {
                    viewModel.selectAll()
                }
                .keyboardShortcut("a", modifiers: [.command])

                Button("選択を1つ上へ") {
                    viewModel.moveSelection(direction: -1)
                }
                .keyboardShortcut(.upArrow, modifiers: [.command])
                .disabled(viewModel.isConverting || viewModel.selectedIDs.isEmpty)

                Button("選択を1つ下へ") {
                    viewModel.moveSelection(direction: 1)
                }
                .keyboardShortcut(.downArrow, modifiers: [.command])
                .disabled(viewModel.isConverting || viewModel.selectedIDs.isEmpty)

                Button("選択を一覧から外す") {
                    viewModel.removeSelected()
                }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(viewModel.isConverting || viewModel.selectedIDs.isEmpty)
            }
            CommandGroup(after: .toolbar) {
                Button("インスペクタを表示/非表示") {
                    viewModel.inspectorVisible.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Picker("表示形式", selection: $viewModel.isGridView) {
                    Text("リスト表示").tag(false)
                    Text("グリッド表示").tag(true)
                }
            }
        }
    }
}
