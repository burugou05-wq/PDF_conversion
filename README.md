# 画像 → PDF 変換ツール v2.3.3.2

Windows 11向けのネイティブ画面（WinUI 3）で、画像を並べてPDFにまとめるツールです。画像の追加・フォルダー追加、順番変更、検索、リスト／グリッド表示、プレビューと画像情報（寸法・DPI・ICC）、ドラッグ＆ドロップに対応します。新しいバージョンは起動時に確認し、画面から更新できます。CLIからも同じ変換エンジンを利用できます。

今回の変更内容は [更新履歴（一般ユーザー向け）](CHANGELOG.md) をご覧ください。

## インストーラーのダウンロード（一般ユーザー向け）

### Windows 版
[最新のGitHub Release](https://github.com/burugou05-wq/PDF_conversion/releases/latest) の「Assets」から、`ImageToPDF-Setup-v<version>-Windows-x64.exe` をダウンロードして実行してください。ZIPの展開や、Pythonのインストール、管理者権限は不要です。

### macOS 版（Intel Mac / macOS 26 Tahoe 向け）
[最新のGitHub Release](https://github.com/burugou05-wq/PDF_conversion/releases/latest) の「Assets」から、`ImageToPDF-v<version>-macOS-x86_64.dmg` をダウンロードして開き、`画像PDF変換ツール.app` を Applications へドラッグしてください。Python 環境は不要なネイティブ SwiftUI（Liquid Glass）アプリです。詳細は [`macos/README.md`](macos/README.md) を参照してください。

- ユーザー領域（既定では `%LOCALAPPDATA%\Programs\ImageToPDF\ImageToPDF.exe`）にインストールされ、スタートメニューにショートカットを作成します。インストール画面の**「デスクトップ上にアイコンを作成する」チェックボックス**でデスクトップショートカットの有無を選べます。
- 初回起動時、アプリ内の変換エンジンを `%LOCALAPPDATA%\ImageToPDF\worker` に展開します。
- Windowsの「設定 ＞ アプリ ＞ インストールされているアプリ」からアンインストールでき、展開された変換ワーカーやキャッシュ（`%LOCALAPPDATA%\ImageToPDF`）もまとめて削除されます。
- 正式配布物にコード署名（Authenticode）はありません。警告が出た場合は入手元を確認し、セキュリティソフトが危険と判定したファイルは実行しないでください。
- 同じ Release の `SHA256SUMS.txt` と `SHA256SUMS.txt.sig` で、ダウンロードしたインストーラーのSHA-256とその署名を確認できます（[RELEASING.md](RELEASING.md)）。
- 新しいバージョンは起動時に確認します（[アップデート](#アップデート)）。右上のバージョン表示をタップすると、更新内容と「更新する」ボタンが開きます。

検証状況と制限は [更新履歴](CHANGELOG.md) をご確認ください。

## 動作環境

- Windows 10（2004 / ビルド19041以降）または Windows 11、64bit（x64）
- EXE利用時: Pythonのインストール不要
- ソース実行・ビルド: Python 3.10〜3.12（推奨3.11）。WinUI版のビルドには .NET 8 SDK と Visual Studio 2022 のMSBuildが必要です
- CLIと変換テストはLinuxでも実行可能

## 開発の起動

WinUI版の開発手順は [`winui/README.md`](winui/README.md) を参照してください。

Python変換エンジンのテストや CLI は、PowerShellでこのフォルダを開いて次を実行します。

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
# AVIF/HEIFを使う場合
.\.venv\Scripts\python.exe -m pip install -r requirements-optional.txt
```

基本対応形式: JPEG / PNG / WebP / BMP / GIF / TIFF。
AVIF対応はPillowの機能または追加プラグイン、HEIF/HEIC対応は追加プラグインが必要です。利用できない形式は理由付きでスキップされます。

## 操作

1. 「ファイルを追加」で画像・PDFを選ぶか、「フォルダーを追加」で対象フォルダーを選びます。ファイルやフォルダーをウィンドウにドラッグ＆ドロップすることもできます。
2. 「上へ」「下へ」、または「その他」→「選択を先頭へ／末尾へ」で順番を変更します。追加順（名前順・数字順・更新日時順）は、フォルダーから追加するときだけでなく、複数ファイルをまとめて追加・ドロップしたときの並び方も決めます（掴んだファイルやクリックした順には依存しません）。
3. 一覧の画像をクリックすると選択してプレビューを表示します。Ctrl+クリックで選択の追加・解除、Shift+クリックで範囲選択ができます。検索欄で表示を絞り込めます。「リスト」「グリッド」で表示を切り替えられ、グリッドはサムネイルを並べます（画面に見えている分だけを読み込みます）。
4. 左下のプレビュー欄に、ファイル名・幅×高さpx（フレーム数）・DPIとその取得元・元寸法(mm)・ICCプロファイルを表示します。
5. 右側の「基本設定」で画質・用紙・余白を選びます。「レイアウト」に配置・背景・自動回転・拡大、「PDF情報・しおり」に文書情報としおり、「詳細設定」にDPI不明時の既定値があります。選択したファイルのプレビューと画像情報は左下に表示します。
6. 下部の保存先に `.pdf` のパスを指定し、「PDFに保存」を押します。保存先・変換・完了後に開く・進捗・キャンセルは設定欄のスクロールに関係なく表示されます。
7. 右上のバージョン表示をタップすると、現在のバージョンと更新情報が開きます。新しい版があると、バージョン表示の右上に青い点が出ます。

- 検索は表示の絞り込みのみです。PDFには一覧の全画像が入ります。
- 検索中の削除・移動は選択したファイルに作用します。非表示のファイルも含む全体順序を変更します。
- フォルダモードの並び順: 名前、番号順（自然な数字順）、更新日（新しい順）。一覧はメモリにキャッシュし、検索文字の入力で再スキャンしません。フォルダーの内容が変わった場合は、一覧から外して追加し直してください。
- サブフォルダは対象外です。
- 既存のPDFも一覧に追加できます。ページをそのまま差し込み、用紙・画質の設定は適用しません。
- 一覧の項目はドラッグで並べ替えられます（検索中は不可）。Delete キーで削除、Ctrl+A で全選択、右クリックでメニューが開きます。
- 複数ページTIFF、アニメーションGIF/WebP等は全フレームをページ化します。カメラ・スマホのMPO形式（複数画像JPEG）は先頭の主画像のみを1ページにします。
- 壊れた入力はファイル単位でスキップし、完了時に理由を表示します。途中フレームが壊れた場合、そのファイル全体をスキップします。

## 設定プリセット

画面上部の「設定プリセット」を選ぶと、画質・用紙・余白・DPI・背景・自動回転・
拡大・配置・しおり・完了後に開く設定をまとめて適用します。

| 標準プリセット | 主な設定 |
|---|---|
| 提出書類用 | 元画質優先、A4、余白10 mm、ファイルごとのしおりあり |
| 写真用 | 元画質優先、元のサイズ、余白なし |
| メール添付用 | 軽量化、A4、余白5 mm、最大120 DPI、JPEG品質75 |

- 上部の「管理」→「現在の設定に名前を付けて保存」で自分用プリセットを保存できます（名前は1〜60文字）。
- 保存済みの自分用プリセットを選び、設定を調整して「管理」→「選択したプリセットを上書き」で更新できます。
- 「管理」→「選択したプリセットを削除」で自分用プリセットを削除できます。上書き・削除には確認が表示されます。
- 標準プリセットは上書き・削除できません。調整した設定は別名で保存してください。
- 適用後も各設定を変更できます。変更をプリセットへ残すには「上書き」を使います。
- 保存先、入力ファイルとその順番、文書情報（作成者を含む）、一覧表示やウィンドウ状態はプリセットに含みません。
- 自分用プリセットは `%LOCALAPPDATA%\ImageToPDF\presets.json` に保存され、次回起動後も利用できます。
  起動時には前回の変換設定を復元し、プリセットを自動で適用し直すことはありません。
- PDF入力にはプリセットの用紙・画質・配置設定は適用されません。メール添付用でも、
  元の画像・PDFによっては出力サイズが小さくならない場合があります。

## 画質と用紙の仕様

### 元画質優先

- 透過なし・向き補正不要の単一JPEG/PNGは直接取り込みます。JPEGの圧縮データは保持され、全画素のデコードも行いません。MPO形式（複数画像JPEG）は先頭の主画像のバイト列をそのまま埋め込みます。
- CCITT Group 4圧縮の白黒TIFF（スキャン文書で一般的）は、ファックスデータをそのままPDFに埋め込みます。グレースケール・白黒画像をRGBに展開しないため、サイズが膨らみません。
- その他の画像はデコードし、EXIF方向を補正、必要に応じて背景合成してPNGへ変換します。このときグレースケール・白黒はモードを保ちます。
- 再エンコード時は元画像のICCプロファイルを保持します。iPhoneのDisplay P3やAdobe RGBの画像も、PDF内でICCベースの色空間として埋め込まれます。CMYK画像はICCプロファイルに基づきLittleCMSでsRGBに変換します（プロファイルがない場合は単純変換）。
- 用紙サイズと余白のために画像を再圧縮することはありません。PDF上の配置サイズで調整します。
- 「すべてのメタデータ・ビット深度を完全保存」するモードではありません。16bit画像は8bitに変換されます。

### 軽量化

- PDF上の表示寸法に対して最大150dpiへ縮小し、JPEG品質85で保存します。拡大しません。
- 画像内容によってはファイルが小さくならない場合があります。

### 用紙と余白

- A4 / A3 / A5 / B4 / B5 / Letter / Legal / はがき / L判 / 2L判 と、カスタム（幅×高さ mm、10〜5000）の物理寸法をPDFのポイント座標で設定します。
- 画像は中央・上寄せ・左上のいずれかに配置し、余白内に収めます。既定では元の物理寸法より大きく拡大しません。「小さな画像を用紙いっぱいに拡大」で拡大を許可できます。
- 横長画像の用紙自動回転は解除できます。
- 「元のサイズ」では元画像のDPIを参照し、不正・不明なら96dpiとして計算します。
- 余白は0〜100mmです。背景色は画像の透過部分への合成色であり、PDFの余白は通常白表示です。

## 保存・キャンセル

出力先と同じフォルダに一時ファイルを保存し、完成してから公開します。既存PDFの上書きは明示確認が必要です。キャンセルや保存失敗では既存PDFを置き換えません。

上書きなしの公開は、Windowsでは既存ファイルを決して上書きしない `os.rename` を使うため、NTFSだけでなくexFAT/FAT32のUSBメモリやSDカードにも保存できます。POSIX環境ではハードリンクで同じ保証を得ます。安全性を優先し、直接書き込みへのフォールバックは行いません。

キャンセルは画像・フレーム間と保存前に確認します。実行中の画像デコードやPDF書き込みを強制中断しないため、反映まで時間がかかる場合があります。「キャンセル中…」の表示中は処理の終了通知を待ち、次の変換や画像のドロップを受け付けません。保存完了とキャンセルが行き違った場合は、ワーカーが返した実際の完了結果を表示します。

## アップデート

起動すると、GitHubのリリースを確認します（6時間に1回。結果は `%LOCALAPPDATA%\ImageToPDF\update-cache.json` に保存）。新しい版があるときだけ、右上のバージョン表示に青い点が付きます。

バージョン表示をタップすると次を表示します。

- 現在のバージョンと、最後に確認した日時
- 新しい版のタグ・公開日・ダウンロードサイズ・更新内容（CHANGELOGの該当セクション）
- 「更新する」ボタン（最新のときは「リリースページを開く」のみ）

「更新する」を押すと、新しいインストーラー・`SHA256SUMS.txt`・`SHA256SUMS.txt.sig` を `%LOCALAPPDATA%\ImageToPDF\updates\<タグ>\` へダウンロードし、**アプリに埋め込んだ公開鍵でチェックサムファイルの署名（ECDSA P-256）を検証**してから、タグ・サイズ・SHA-256・実行ファイル形式を確認してサイレント更新（上書きインストール＋自動再起動）を行います。確認に失敗したファイルは削除して中止し、今のアプリはそのまま使えます。

- SHA-256 の照合だけでは「壊れていないこと」しか分かりません。そのため署名を検証し、署名にない Release や署名のないチェックサムでは更新しません。MZ ヘッダーの確認は形式チェック（破損の早期検出）です。
- 配布先は `github.com` と GitHub の配信ホスト（`*.githubusercontent.com` 等）に限定し、リダイレクト先も1ホップずつ検査します。`update-cache.json` を書き換えられてても他のホストへは接続しません。
- ダウンロードはヘッダー待ち30秒・本体の無通信60秒で打ち切ります。起動時の Release API 確認は15秒です。

- インストール先の `ImageToPDF.exe` を同じ場所で上書きするため、古いEXEが残らず、デスクトップやスタートメニューのショートカットもそのまま使えます（管理者権限も不要です）。
- 更新完了後の再起動時に、`%LOCALAPPDATA%\ImageToPDF\updates\` 内のインストーラーは自動で削除されます。
- 署名付きチェックサムが公開されていないリリースは、安全のため自動更新を中止します（リリースページからの手動更新を案内します）。
- 通信先は `api.github.com`（リリース情報）と `github.com` / GitHub の配信ホスト（配布ファイル）だけです。送信するのはUser-Agentなどの標準ヘッダーだけで、利用状況は送りません。
- 自動確認を止めたいときは、環境変数 `IMAGETOPDF_DISABLE_UPDATE_CHECK` に値を設定して起動します。バージョン表示から手動で確認することはできます。
- 配布形式はインストーラーのみです。単体 EXE 版（v2.3.0.x）の更新経路は削除しました。v2.3.0.0 / v2.3.0.1 をお使いの場合は、旧アプリ側の更新機能でインストーラーが開きます（旧アプリは署名を検証しないため、可能ならリリースページから手動で最新版をインストールしてください）。以前の版は v2.3.1.0 以降、インストール先（`%LOCALAPPDATA%\Programs\ImageToPDF\ImageToPDF.exe`）で上書き更新されます。
- 配布物にはコード署名がなく、自動更新で取得したファイルには Mark of the Web が付かないため、SmartScreen の確認を通らずにサイレントインストールされます。未対応のリスクと対策は [RELEASING.md](RELEASING.md#残っているリスク未対応) を参照してください。

## インストーラーのビルド（正式版: WinUI 3 + Inno Setup）

Windows 11 / 10 x64 で、PowerShellから次を実行します。Python 3.10〜3.12、.NET 8 SDK、Visual Studio 2022 のMSBuild、Inno Setup 6 が必要です。

```powershell
.\build_winui.ps1
```

テスト・コードチェック後、次を作成して検証します。

- `dist\ImageToPDF-Setup-v<version>-Windows-x64.exe`: 配布用のインストーラー（Releaseに添付するファイル）
- `dist\SHA256SUMS.txt`: `# tag: v<version>` 行と上記インストーラーのSHA-256（Release時に `SHA256SUMS.txt.sig` で署名されます）

スクリプトはPyInstallerで変換ワーカー（`ImageToPDFWorker.exe`）を作り、WinUI版EXEの中に埋め込みます。公開されたEXEを一時フォルダーへ単独でコピーし、次を確認します。

- 日本語パスの画像を、埋め込みワーカーでPDFに変換できること
- ウィンドウが表示されて起動できること

GitHub Actions（`ci.yml`）は、テスト成功後に上記のWinUI版をビルドします。`app_config.py` のバージョンに一致する `v<バージョン>` タグをpushすると、保護された `release` environment での承認を経て、インストーラー・署名付きチェックサム・ライセンス文書をGitHub Releaseに公開します。CHANGELOG.mdの該当セクションがリリースノートになります。

**既存 Release の Assets は変更できません。** 同名タグの Release が存在する場合 `publish-release` は失敗し、`--clobber` による上書きは行いません。また `workflow_dispatch` からの手動実行では公開ジョブ自体が動きません（テストとビルドのみ）。署名鍵・Immutable Releases・タグ保護の設定は [RELEASING.md](RELEASING.md) を参照してください。

## WinUI 3版・macOS版の開発

- Windows 向け WinUI 3 画面は `winui/ImageToPDF.WinUI/` にあります。開発手順と構成は [`winui/README.md`](winui/README.md) を参照してください。
- macOS 26 Tahoe 向け SwiftUI（Liquid Glass）版は `macos/` にあります。ビルド・テスト手順と構成は [`macos/README.md`](macos/README.md) を参照してください。

両プラットフォームのアップデート確認機能は、Windows 版は `ImageToPDF-Setup-*.exe` のみ（かつ署名・PE ヘッダ検証）、macOS 版は `ImageToPDF-*-macOS-*.dmg` のみを対象としており、異なる OS 向けの配布物を誤って取得・適用することはありません。

## CLI

```powershell
.\.venv\Scripts\python.exe cli.py image1.jpg image2.png -o result.pdf --page A4 --margin 10
.\.venv\Scripts\python.exe cli.py .\images -o result.pdf --quality compact --overwrite
```

終了コード: `0`=成功、`1`=失敗、`2`=一部スキップして成功。

## 開発・テスト

```powershell
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
.\.venv\Scripts\python.exe -m pytest -q
.\.venv\Scripts\python.exe -m ruff check .
```

CIはWindows/LinuxのPython 3.10〜3.12でテストし、Windows上でWinUI版の単一EXEを生成します。バージョンタグ（`v` + app_config.py のVERSION）からはGitHub Releaseも公開します。
直接依存は固定しています。完全な推移依存ロックではありません。依存とGitHub Actionsの更新はDependabotが週次で提案します（ActionsはコミットSHAに固定しています）。

Linux / macOS でCLIとテストを使う場合も、仮想環境を作ってから同じコマンドを実行します（システムのpipはPEP 668で拒否されることがあります）。

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-dev.txt -r requirements-optional.txt
.venv/bin/python -m pytest -q
.venv/bin/python -m ruff check .
```

## ライセンス

このリポジトリのコードはMIT License（[LICENSE](LICENSE)）の下で公開しています。配布物に含まれる依存ライブラリのライセンスと、特にpillow-heifのバイナリwheel（GPLv2）に関する注意は [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) を確認してください。

構成:

- `winui/ImageToPDF.WinUI/`: WinUI 3画面（C#）
- `winui/ImageToPDF.WinUI/Services/UpdateChecker.cs` / `UpdateDownloader.cs`: リリースの確認（解析・キャッシュ）と、取得・SHA-256照合・起動
- `winui/ImageToPDF.WinUI/UpdateDialog.xaml`: バージョン表示から開く更新ダイアログ
- `conversion_worker.py`: 変換ワーカー（JSON Lines）。PyInstallerで `ImageToPDFWorker.exe` にしてEXEへ埋め込みます
- `image_processor.py`: 変換エンジン（画像処理、PDF配置、安全な保存）
- `cli.py`: CLI（Pythonソースから実行）
- `file_model.py`: ファイル一覧の管理と並び替え（CLIでも利用）
- `app_config.py`: 名前・バージョン
- `tests/`: 選択操作、用紙寸法、画像処理、キャンセル、ワーカープロトコルの回帰テスト
- `build_winui.ps1`: 正式版のWinUI単一EXEのビルドと検証

## 制限・運用

- 変換設定とウィンドウサイズは `%LOCALAPPDATA%\ImageToPDF\settings.json` に保存し、次回起動時に復元します。ファイルを削除すると初期値に戻ります。
- グリッド表示のサムネイルは、画面に見えている分だけを作り、最近使った順に最大128枚をメモリに保持します。上限を超えた分は解放し、再び表示されるときに作り直します。
- 画像前処理は逐次実行し、巨大画像の同時展開を避けます。ただしPDF結合のオブジェクトはメモリに保持されるため、無制限の大量画像処理を保証しません。
- 画像パーサーの安全性のため、Pillowの巨大画像保護を無効にしていません。
- ログ: 起動、変換の開始・完了・キャンセル・失敗理由、スキップした画像、ワーカーの起動と終了を `%LOCALAPPDATA%\ImageToPDF\app.log` に記録します。1MBを超えると `app.log.1`〜`app.log.3` へ繰り下げ、最大4ファイル（約4MB）まで保持します。画像パスや失敗理由を含むため、共有前に内容を確認してください。
- WinUI版が展開する変換エンジンは `%LOCALAPPDATA%\ImageToPDF\worker` にあります。古いバージョンのフォルダーは自動では削除しません。不要になったら手動で削除できます。
- 配布ライセンスはMIT Licenseです。依存ライブラリの条件（img2pdfのLGPL、pillow-heifバイナリwheelのGPLv2など）は [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) を参照してください。
