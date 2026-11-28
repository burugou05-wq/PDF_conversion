# 画像 → PDF 変換ツール（macOS 版）

macOS 26 (Tahoe) 向けのネイティブ SwiftUI / Liquid Glass アプリです。Windows 版（WinUI 3）の全機能を、Python ランタイム不要の macOS ネイティブ変換エンジン（`ImageIO` / `CoreGraphics` / `PDFKit`）と Apple 純正準拠の Liquid Glass UI へ移植しています。

## 対応環境

- **OS**: macOS 26.0 以降（Liquid Glass API 使用）
- **アーキテクチャ**: Intel Mac（`x86_64`）
- **ビルド環境**: Xcode Command Line Tools（Swift 6.0 以降 / macOS 26 SDK）

## 配布 DMG のインストール

1. [GitHub Releases](https://github.com/burugou05-wq/PDF_conversion/releases/latest) から `ImageToPDF-v<version>-macOS-x86_64.dmg` をダウンロードして開きます。
2. `画像PDF変換ツール.app` を `Applications` フォルダへドラッグ＆ドロップします。
3. アドホック署名のため、初回起動時に Gatekeeper の確認が出た場合は、アプリを右クリック（または Control+クリック）して「開く」、または「システム設定 ＞ プライバシーとセキュリティ」から許可してください。

## 主な機能

- **入力形式**: JPEG (`.jpg` / `.jpeg` / `.jfif` / `.jpe`), PNG, HEIC / HEIF, AVIF, WebP, BMP, GIF, TIFF（マルチフレーム対応）, 既存 PDF（ページそのまま結合）
- **一覧操作**: リスト／グリッド表示切替（128 件の LRU サムネイルキャッシュ）、検索絞り込み、ドラッグ並べ替え、上下／先頭／末尾移動、右クリックメニュー（Finder で表示・パスコピー・相対削除）、追加時の並び順指定（名前順・数字順・更新日時順）
- **変換設定インスペクタ**:
  - 画質: 元画質優先 / 軽量化（最大 DPI・JPEG 品質指定）
  - 用紙: 元のサイズ / A4 / A3 / A5 / B4 / B5 / Letter / Legal / はがき / L判 / 2L判 / カスタム（10〜5000 mm）、余白（0〜100 mm）
  - レイアウト: 横長用紙への自動回転、用紙サイズへ拡大（Fit to Page）、配置（中央・上寄せ・左上）、透過部分の背景色（白・黒・グレー）
  - PDF 情報・しおり: ファイルごとのしおり生成、タイトル・作成者・件名・キーワード設定
  - プレビューと詳細情報: 寸法・フレーム数・DPI と取得元・物理寸法 (mm)・ICC プロファイル確認
- **プリセット & 設定永続化**: 標準プリセット 3 種（提出書類用・写真用・メール添付用）とカスタムプリセットの保存・上書き・削除（`~/Library/Application Support/ImageToPDF/`）
- **アップデート確認**: GitHub Releases を確認し、macOS 用 `.dmg` アセット（`ImageToPDF-*-macOS-*.dmg`）のみを検出・ダウンロードします（Windows 用 `.exe` は対象外）。

## ソースからのビルド・テスト（Intel Mac）

```bash
cd macos

# ユニットテスト（Swift Testing）
swift test --arch x86_64 \
  -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -F -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib

# .app バンドル作成 -> dist/画像PDF変換ツール.app
./scripts/build_app.sh

# DMG 作成 -> dist/ImageToPDF-v2.3.3.2-macOS-x86_64.dmg
./scripts/build_dmg.sh
```

## 構成

- `Package.swift`: SwiftPM パッケージ定義
- `Sources/PDFConversionCore/`: 変換エンジン（`PDFConversionEngine.swift`）、画像・PDF 検査（`ImageInspectionEngine.swift`）、並び替え・重複排除（`FileOrdering.swift`）、プリセット・設定（`PresetsAndSettings.swift`）、アップデート確認（`UpdateService.swift`）
- `Sources/PDFConversionApp/`: Liquid Glass SwiftUI フロントエンド（`ContentView.swift`, `InspectorView.swift`, `AppViewModel.swift`, `DialogsAndSheets.swift`, `PDFConversionApp.swift`）
- `Tests/PDFConversionCoreTests/`: コアエンジンおよびアップデート判定のユニットテスト
- `scripts/`: アイコン生成（`generate_icon.swift`）、`.app` ビルド（`build_app.sh`）、`.dmg` 作成（`build_dmg.sh`）
