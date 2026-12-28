APP_BUNDLE := dist/MacClipy.app
override DISTRIBUTION_BUNDLE_ID := jp.techguide.macclipy
override DEVELOPMENT_BUNDLE_ID := jp.techguide.macclipy.development
BUILD_CONFIG ?= release
APP_VERSION ?= 0.1.0
BUILD_NUMBER ?= 1
DEVELOPMENT_CRASH_MODAL_ENABLED ?= 0
LOCAL_BUILD = SIGNING_MODE=adhoc BUILD_CONFIG="$(BUILD_CONFIG)" APP_VERSION="$(APP_VERSION)" BUILD_NUMBER="$(BUILD_NUMBER)" \
	DEVELOPMENT_CRASH_MODAL_ENABLED="$(DEVELOPMENT_CRASH_MODAL_ENABLED)" scripts/build-app.sh

.PHONY: build-app check format package-release reapply-local run

build-app:
	@$(LOCAL_BUILD)

check:
	@SIGNING_MODE=adhoc scripts/check.sh

format:
	@scripts/format.sh

package-release:
	@APP_VERSION="$(APP_VERSION)" BUILD_NUMBER="$(BUILD_NUMBER)" scripts/package-release.sh

reapply-local:
	@BUNDLE_ID="$(DISTRIBUTION_BUNDLE_ID)" scripts/app-lifecycle.swift quit-and-wait
	@BUNDLE_ID="$(DEVELOPMENT_BUNDLE_ID)" scripts/app-lifecycle.swift quit-and-wait
	@$(LOCAL_BUILD)
	@open "$(APP_BUNDLE)"
	@BUNDLE_ID="$(DEVELOPMENT_BUNDLE_ID)" scripts/app-lifecycle.swift wait-running

run: BUILD_CONFIG = debug
run: DEVELOPMENT_CRASH_MODAL_ENABLED = 1
run: reapply-local
