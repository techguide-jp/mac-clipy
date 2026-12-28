#!/usr/bin/env bash
# 署名の異なるアプリでログイン項目やアクセシビリティ許可が混同されないよう、
# ビルド構成や環境変数の Bundle ID にかかわらず、署名方式で決める。
SIGNING_MODE="${SIGNING_MODE:-adhoc}"
case "$SIGNING_MODE" in
  adhoc)
    BUNDLE_ID="jp.techguide.macclipy.development"
    BUNDLE_DISPLAY_NAME="MacClipy Development"
    ;;
  developer-id)
    BUNDLE_ID="jp.techguide.macclipy"
    BUNDLE_DISPLAY_NAME="MacClipy"
    ;;
  *)
    echo "SIGNING_MODE must be adhoc or developer-id." >&2
    exit 1
    ;;
esac
