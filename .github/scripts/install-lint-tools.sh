#!/usr/bin/env bash
set -euo pipefail

# Intel ランナーでも同じバージョンを使い、検査ツール自体のソースビルドを避ける。
tools_dir="$(mktemp -d "$RUNNER_TEMP/macclipy-lint.XXXXXXXX")"
cd "$tools_dir"

install_tool() {
  local name="$1" url="$2" checksum="$3"
  curl --fail --silent --show-error --location --proto '=https' --retry 3 "$url" -o "$name.zip"
  printf '%s  %s.zip\n' "$checksum" "$name" | shasum -a 256 -c -
  unzip -q "$name.zip" "$name"
  chmod +x "$name"
  "./$name" --version
}

install_tool swiftlint \
  'https://github.com/realm/SwiftLint/releases/download/0.63.2/portable_swiftlint.zip' \
  'c59a405c85f95b92ced677a500804e081596a4cae4a6a485af76065557d6ed29'
install_tool swiftformat \
  'https://github.com/nicklockwood/SwiftFormat/releases/download/0.61.1/swiftformat.zip' \
  'b990400779aceb7d7020796eb9ba814d4480543f671d38fc0ff48cb72f04c584'

echo "$tools_dir" >> "$GITHUB_PATH"
