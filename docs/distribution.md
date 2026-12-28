# MacClipy 初回配布手順

## 配布の前提

- 公式配布ページは TechGuide: https://techguide.jp/macclipy/
- 配布ファイルは GitHub Releases に置き、公式配布ページのダウンロードボタンから最新版へ誘導する。
- GitHub Release 版は Developer ID 署名・公証済み DMG として配布する。
- ローカル実行や手元検証の既定は ad-hoc 署名のままにし、Bundle ID `jp.techguide.macclipy.development` で配布版の権限と分離する。
- 配布版の Bundle ID は `jp.techguide.macclipy` に固定する。
- 配布用 app binary は Apple Silicon / Intel 両対応の universal binary として生成する。
- 自社配布版のアップデート確認は Sparkle 2 を使う。
- appcast は GitHub Releases の `appcast.xml` を正とする。
- このリポジトリには OSS ライセンスを付与しない。バイナリは無償利用可、ソースコードの複製・改変・再配布は別途許諾が必要。

証明書、GitHub Secrets、Developer ID 署名、公証、Sparkle appcast の詳細な運用手順は [自社配布リリース Runbook](./release-runbook.md) を参照する。

## DMG 作成

次のコマンドは既定でローカル検証用の DMG を生成する。

```bash
cd /Users/yuta/works/mac-clipy
APP_VERSION=0.1.0 BUILD_NUMBER=1 scripts/package-release.sh
```

生成物:

- `dist/release/MacClipy-v0.1.0.dmg`
- `dist/release/MacClipy-v0.1.0.dmg.sha256`
- `dist/release/appcast.xml`（GitHub Actions の release workflow で生成）

`scripts/package-release.sh` は `scripts/check.sh` を実行してから、DMG 内に `MacClipy.app` と `/Applications` symlink を配置する。
DMG には背景画像、ウィンドウサイズ、アイコン位置を焼き込み、開いた時にドラッグインストールの導線が見えるようにする。
ローカルでは Finder を使う。GitHub Actions では Finder の応答待ちを避けるため、配布ジョブ内だけでハッシュを固定した `ds-store` と `mac-alias` を使って配置情報を作成し、読み戻して確認する。アプリにはこれらのツールを同梱しない。
このスクリプトは `x86_64 arm64` の universal binary を検証する。
`scripts/app-identity.sh` は署名方式に応じて Bundle ID と表示名を決める。`BUNDLE_ID` や `BUNDLE_DISPLAY_NAME` を外部から指定しても変更されない。

| 署名方式 | Bundle ID | 表示名 |
| --- | --- | --- |
| `adhoc`（既定） | `jp.techguide.macclipy.development` | MacClipy Development |
| `developer-id` | `jp.techguide.macclipy` | MacClipy |

Developer ID 署名・公証を行う場合は、`SIGNING_MODE=developer-id` で実行する。
このモードでは `DEVELOPER_ID_APPLICATION`、`APPLE_ID`、`APPLE_TEAM_ID`、`APPLE_APP_SPECIFIC_PASSWORD`、`SPARKLE_PUBLIC_ED_KEY` が必須になる。

## GitHub Release 作成

tag push で `.github/workflows/release.yml` が実行される。

```bash
git tag v0.1.0
git push origin v0.1.0
```

手動で出す場合は GitHub Actions の `Release` workflow を `version=0.1.0` で実行する。

release workflow には次の GitHub Secrets が必要:

- `MACOS_CERTIFICATE_P12_BASE64`
- `MACOS_CERTIFICATE_PASSWORD`
- `DEVELOPER_ID_APPLICATION`
- `APPLE_ID`
- `APPLE_TEAM_ID`
- `APPLE_APP_SPECIFIC_PASSWORD`
- `SPARKLE_PUBLIC_ED_KEY`
- `SPARKLE_ED_PRIVATE_KEY`

workflow は一時 keychain に証明書を import し、app bundle と DMG を Developer ID 署名し、`xcrun notarytool` で公証、`xcrun stapler` で ticket を staple する。
その後 `scripts/generate-appcast.sh` で Sparkle appcast を生成し、DMG、checksum、`appcast.xml` を GitHub Release にアップロードする。

## 自社 LP 掲載文面

```text
MacClipy は macOS 用のメニューバー常駐クリップボード管理アプリです。
コピーしたテキスト履歴を自動保存し、メニューバーやショートカットからすぐに呼び出せます。

無料でダウンロード:
https://techguide.jp/macclipy/
```

ボタン文言:

```text
MacClipy を無料でダウンロード
```

## 利用者向け注意

GitHub Release 版は Developer ID 署名・公証済みのため、通常は Gatekeeper のブロックなしで起動できる。
手元で作った ad-hoc 署名版はローカル検証用とし、配布版のインストール先に上書きしない。

履歴ポップアップまたはメニューバーから選んだ履歴は、最後に操作していた通常アプリへ自動貼り付けされる。
自動貼り付けには、`システム設定 > プライバシーとセキュリティ > アクセシビリティ` で MacClipy を許可してもらう。
権限がない場合や貼り付け先を開けない場合でもコピーは完了しているため、案内に従って貼り付け先で `Command + V` を押してもらう。

## 次フェーズ候補

- フリーミアム化する場合は、課金状態の保存、機能制限、ライセンス検証、サポート導線を別 issue として設計する。
