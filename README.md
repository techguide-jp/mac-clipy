# MacClipy

MacClipy は macOS 用のメニューバー常駐クリップボード管理アプリです。

## ダウンロード

最新版は [MacClipy 公式配布ページ](https://techguide.jp/macclipy/) からダウンロードできます。

配布ファイルは GitHub Releases に置き、公式配布ページから最新版へ案内します。配布版 DMG は Developer ID 署名・公証済みです。アプリ内の「アップデートを確認...」から新しいバージョンを確認できます。

正式版は初期設定で更新を自動確認し、通常の更新をダウンロードしてインストール後に MacClipy を再起動します。「設定 → 一般 → アップデート」で自動確認と自動ダウンロード・インストールを個別に変更できます。以前にオフにした設定は引き継がれます。

## 主な機能

- テキストと画像のコピー履歴をこのMacに自動保存
- URL・メールアドレス・電話番号・画像の絞り込みとキーワード検索
- 複数の履歴をコピー順または選択順で1件ずつ貼り付け
- 履歴の保存期間を1日・7日・30日・90日・180日・無期限から選択
- メニューバーから直近 10 件を即時貼り付け
- `Shift + Command + V` でマウス位置に検索付き履歴ポップオーバーを表示
- 履歴ポップオーバーで選んだ項目をコピーし、アクセシビリティ権限があれば直前のアプリへ即時貼り付け
- メニューバーからショートカットと同じ検索付き履歴ポップオーバーを表示
- `Option + Command + V` でお気に入りだけを表示
- ログイン時に起動する設定
- Sparkle による正式版の自動更新
- 初回起動時の使い方ガイドとメニューバーからの再表示
- アプリ選択式の「履歴に保存しないアプリ」設定
- コピー履歴保存の一時停止、履歴削除、ショートカット変更、SwiftUI 設定画面
- 匿名の初回起動・常駐・明示的な利用・機能別日次回数の計測と、設定からの送信停止

## 開発

```bash
cd /Users/yuta/works/mac-clipy
scripts/check.sh
```

`scripts/check.sh` はテスト、warnings-as-errors の release build、`.app` 生成、`Info.plist` 検証をまとめて実行します。
SwiftLint / SwiftFormat がインストールされている環境では lint も実行します。
品質ゲートの詳細は [docs/quality-gates.md](docs/quality-gates.md) にまとめています。
初回配布の作業手順は [docs/distribution.md](docs/distribution.md) にまとめています。

## 主なディレクトリ構成

- `Sources/MacClipy/App`: SwiftUI lifecycle、AppKit bridge、status item、floating panel
- `Sources/MacClipy/Analytics`: 匿名インストールID、送信スケジュール、first-party APIクライアント
- `Sources/MacClipy/Clipboard`: 履歴モデル、保存、監視、貼り付け処理
- `Sources/MacClipy/Favorites`: お気に入りとフォルダの保存、SwiftUI 向け model
- `Sources/MacClipy/HotKeys`: `KeyboardShortcuts` の name 定義と旧設定移行 helper
- `Sources/MacClipy/UI`: SwiftUI の履歴ポップアップ、設定画面、key event bridge
- `Sources/MacClipy/Support`: Defaults 設定、旧設定移行、ローカライズなどの共通処理
- `Sources/MacClipy/Resources`: ローカライズリソース

## ローカル .app の作成

```bash
cd /Users/yuta/works/mac-clipy
make reapply-local
```

ローカルビルドは、release 構成でも ad-hoc 署名の開発版です。`make build-app`、`make check`、署名方式を指定しない `scripts/build-app.sh` と `scripts/check.sh` も同じです。
表示名は `MacClipy Development`、Bundle ID は `jp.techguide.macclipy.development` に固定し、配布版のログイン項目とアクセシビリティ許可を分離します。
`make reapply-local` は起動中の配布版と開発版の MacClipy の終了完了を待ってから `dist/MacClipy.app` を作り直し、開発版だけを再起動します。
短い alias として `make run` も使えます。

## DMG の作成

```bash
cd /Users/yuta/works/mac-clipy
APP_VERSION=0.1.0 BUILD_NUMBER=1 scripts/package-release.sh
```

作成されるファイルは `dist/release/MacClipy-v0.1.0.dmg` と `dist/release/MacClipy-v0.1.0.dmg.sha256` です。
DMG の app binary は Apple Silicon / Intel 両対応の universal binary です。
上記のコマンドは既定で ad-hoc 署名の開発版を格納します。Developer ID 署名の配布版だけが表示名 `MacClipy`、Bundle ID `jp.techguide.macclipy` を使います。

Developer ID 署名・公証を行う場合は、GitHub Actions の `Release` workflow で tag または手動実行から作成します。
workflow には Developer ID 証明書、Apple notarization 認証情報、Sparkle EdDSA key の GitHub Secrets が必要です。

## 配布版をログイン時に起動する

1. 公式配布ページから入手した DMG を開き、`MacClipy.app` を `Applications` にドラッグします。
2. 以前のローカル版を使っていた場合は終了し、システム設定のログイン項目から `dist/MacClipy.app` を指す登録を外します。
3. `/Applications/MacClipy.app` を開き、MacClipy の「設定 > 一般 > ログイン時に起動」をオンにします。
4. 「使い方...」で自動貼り付けが「有効済み」と表示されることを確認します。

## データ保存先

- 履歴: `~/Library/Application Support/MacClipy/history.json`
- 画像本体: `~/Library/Application Support/MacClipy/history.images/`
- 設定: `UserDefaults` / `KeyboardShortcuts`
- お気に入り: `~/Library/Application Support/MacClipy/favorites.json`
- 匿名インストールID: macOS Keychain
- 匿名の日次送信済み状態・機能別カウンター: `UserDefaults`

旧バージョンの `~/Library/Application Support/MacClipy/settings.json` は、初回起動時に新しい設定へ一回だけ移行されます。

## 匿名の利用状況

配布版は、ランダムなインストールID、初回起動、その日のプロセス生存、履歴・お気に入りパネルの利用、機能別の日次利用回数、アプリとmacOSのバージョン、CPU種別をTechGuideのfirst-party APIへ送信します。機能別の回数は端末内で日ごとに集計し、完了日分だけを送信します。

クリップボード履歴、お気に入りの内容や表示名、検索文字列、項目・フォルダのID、利用したアプリ名は送信しません。プロセス生存は常駐状態、パネル利用とお気に入りの追加・解除は明示的な利用として別の指標に分けます。

送信は `設定 > 一般 > 匿名の利用状況` から停止できます。ローカルbuild、テスト、`make run`では送信しません。詳細は [MacClipyプライバシーポリシー](https://techguide.jp/macclipy/privacy/) を確認してください。

## 月初のお知らせ・アンケート（導入準備）

月初に当月のお知らせを取得し、端末ごとに月1回だけ自動案内する機能を追加しています。閉じた後もメニューバーの「今月のお知らせ」から確認でき、「設定 > 一般 > 月初のお知らせ」で自動表示を停止できます。日本時間の月を基準にし、アプリが終了中なら次回起動時に取得します。

本文と追加のアンケート質問はTechGuideの月次管理画面で変更します。本文は見出し（`## 見出し`）、太字（`**太字**`）、斜体、リスト、引用、コード、WebリンクのMarkdownに対応しています。アンケートページも同じ書式で表示し、本文のリンク先をコピーできます。古いアプリには装飾を除いた本文を配信します。未設定の月は既定内容を配信し、回答は任意です。名前・メールアドレス・クリップボードの内容・匿名計測IDは回答に含めません。

Webの保存先と管理認証を本番確認するまで、自動案内のbuild設定は無効です。確認後はRelease workflowの `monthly_messages` 入力、repository variableの `MONTHLY_MESSAGES_ENABLED=1`、または配布スクリプトの同名環境変数で有効にできます。設計は [月次フィードバック設計](docs/superpowers/specs/2026-10-02-monthly-feedback-design.md) を参照してください。

## ショートカット

履歴メニューの既定値は `Shift + Command + V`、お気に入りメニューの既定値は `Option + Command + V` です。

設定画面のショートカット recorder で、使いたいキーの組み合わせを実際に押すと即時反映されます。

## 順番に貼り付け

1. `Shift + Command + V` で履歴を開き、「順番に貼り付け」を選びます。
2. 必要な項目をクリックまたは `Return` で選びます。テキストと画像を混ぜて選べます。検索条件を変えても選択は残ります。
3. 「コピー順」（古い順）か「選択順」を選び、番号を確認して「○件をセット」または `Command + Return` で確定します。
4. 貼り付け先の入力欄に移動し、`Control + Command + V` で1件ずつ貼り付けます。次の入力欄への移動は手動です。

メニューバーの数字は残り件数です。メニューからも次の貼り付けや中止ができます。専用ショートカットは残りの項目がある間だけ有効です。選択した順番はアプリ終了時にリセットされます。履歴から削除された項目は対象から外れます。

## 履歴の絞り込みと保存

履歴画面では種類とキーワードを組み合わせて検索できます。URL・メールアドレス・電話番号は本文中に含まれるものも端末内で判定します。選択すると元の全文を貼り付けます。電話番号は日本国内の番号と `+` で始まる国際表記に対応します。

`設定 > 一般 > コピー履歴` で保存期間を設定できます。初期値は無期限で、テキストと画像を合わせて最大200件までです。最後にコピーした時点から24時間を1日と数えます。履歴から貼り直しても期限は延びません。以前のバージョンで保存した履歴には作成日時を使用します。期間を短くして削除対象が発生する場合は、変更前に件数を表示します。お気に入りのテキストは保存期間の対象外です。

画像の保存は初期設定でオンです。画像そのもののコピーに加え、FinderでPNG・JPEG・TIFFの画像ファイルを1枚コピーした場合も、画像本体を履歴に保存します。元のファイルを移動したり別のものをコピーしたりしても、履歴から画像を再利用できます。一覧ではサムネイル・画像ラベル・形式・サイズを表示します。上限は1枚64 MiB・4,000万画素、合計256 MiBです。履歴から消えた画像のファイルも削除します。画像の保存をオフにすると新しい画像の保存が止まり、保存済みの画像は残ります。お気に入りに追加できるのはテキストです。

## 初期設定で履歴に保存しないアプリ

- 1Password
- Bitwarden
- KeePassXC
- キーチェーンアクセス
- MacClipy

機密指定（`org.nspasteboard.ConcealedType`）や一時利用の指定（`org.nspasteboard.TransientType`）が付いたコピーは、複数の項目のうち1件だけに指定がある場合も履歴に保存しません。除外アプリから切り替えた時点までの未処理のコピーも破棄します。コピー元の指定がない場合は、前面アプリと切り替え通知から推定しています。

履歴保存の一時停止中にコピーした内容は、再開後も保存しません。再開後に行った新しいコピーから保存します。

## 保存ファイルを読み込めないとき

`history.json` と `favorites.json` は独立して読み込みます。空になったファイルや破損したファイルへの書き込みは停止し、正常な側は引き続き利用できます。問題のファイルをバックアップから復旧した後、MacClipy を再起動してください。以前の設定を移行できなかった場合は履歴保存が一時停止するため、除外アプリを確認してから再開してください。

## アクセシビリティ権限

履歴ポップアップまたはメニューバーのMacClipyメニューから履歴を選ぶと、最後に操作していた通常アプリへ自動貼り付けします。
MacClipyの設定画面やメニューを操作しても、貼り付け先は上書きされません。

自動貼り付けには、macOS のシステム設定で MacClipy にアクセシビリティ権限を付与する必要があります。
権限がない場合や貼り付け先を開けない場合でも、履歴選択時の再コピーまでは動作します。案内が表示された場合は、貼り付け先で `Command + V` を押してください。

設定場所は `システム設定 > プライバシーとセキュリティ > アクセシビリティ` です。

## ライセンスと利用条件

GitHub Releases で配布する MacClipy のバイナリは無償で利用できます。

このリポジトリには OSS ライセンスを付与していません。ソースコードは閲覧できますが、明示的な許諾なく複製、改変、再配布することはできません。

## 運営・問い合わせ

MacClipy は [TechGuide合同会社](https://techguide.jp/#company) が開発・運営しています。

不具合、使い方、機能へのご要望は [MacClipy専用お問い合わせフォーム](https://techguide.jp/contact/?category=macclipy&subject=MacClipy%E3%81%AB%E3%81%A4%E3%81%84%E3%81%A6) からご連絡ください。
