# tailscale-ios — Resident Tailscale daemon & route guard for jailbroken iOS
#
# Defaults to Theos iPhoneOS16.5 SDK. Override via:
#   make SDK=/path/to/iPhoneOS.sdk

SDK           ?= $(HOME)/theos/sdks/iPhoneOS16.5.sdk
IOS_MIN       ?= 12.0
APP_IOS_MIN   ?= 15.0
ARCH          ?= arm64
IOS_CC        ?= /usr/bin/clang
GO            ?= go
TAILSCALE_REF ?= $(strip $(shell cat UPSTREAM_VERSION))
TAILSCALE_DIR := vendor/tailscale
BUILD_DIR     := build/$(ARCH)

TS_OMIT_TAGS := \
	ts_omit_ace \
	ts_omit_acme \
	ts_omit_appconnectors \
	ts_omit_aws \
	ts_omit_bird \
	ts_omit_c2n \
	ts_omit_captiveportal \
	ts_omit_capture \
	ts_omit_clientupdate \
	ts_omit_cloud \
	ts_omit_completion \
	ts_omit_completion_scripts \
	ts_omit_dbus \
	ts_omit_debug \
	ts_omit_desktop_sessions \
	ts_omit_doctor \
	ts_omit_drive \
	ts_omit_flashappliance \
	ts_omit_iptables \
	ts_omit_kube \
	ts_omit_linuxdnsfight \
	ts_omit_logtail \
	ts_omit_netlog \
	ts_omit_networkmanager \
	ts_omit_outboundproxy \
	ts_omit_portlist \
	ts_omit_posture \
	ts_omit_relayserver \
	ts_omit_resolved \
	ts_omit_sdnotify \
	ts_omit_serve \
	ts_omit_synology \
	ts_omit_syspolicy \
	ts_omit_systray \
	ts_omit_tailnetlock \
	ts_omit_tap \
	ts_omit_tpm \
	ts_omit_useproxy \
	ts_omit_wakeonlan \
	ts_omit_webbrowser \
	ts_omit_webclient

GO_IOS_ENV := \
	GOTOOLCHAIN=auto \
	GOOS=ios \
	GOARCH=$(ARCH) \
	CGO_ENABLED=1 \
	CC=$(IOS_CC) \
	CGO_CFLAGS="-arch $(ARCH) -isysroot $(SDK) -miphoneos-version-min=$(IOS_MIN)" \
	CGO_LDFLAGS="-arch $(ARCH) -isysroot $(SDK) -miphoneos-version-min=$(IOS_MIN)"

TAILSCALED_BIN := $(BUILD_DIR)/tailscaled
TAILSCALE_BIN  := $(BUILD_DIR)/tailscale
GUARD_BIN      := $(BUILD_DIR)/tailscale-route-guard
HELPER_BIN     := $(BUILD_DIR)/taildesk-helper
HELPER_SRCS    := $(wildcard helper/*.c)
HELPER_HDRS    := $(wildcard helper/*.h)
APP_DIR        := $(BUILD_DIR)/TailDesk.app
APP_BIN        := $(APP_DIR)/TailDesk
APP_SRCS       := $(wildcard app/*.m)
APP_HDRS       := $(wildcard app/*.h)
PATCH_FILES    := $(wildcard patches/*.patch)
PATCH_STAMP    := $(BUILD_DIR)/.patched

.PHONY: all fetch patch binaries app deb-rootless deb-roothide deb clean check-upstream sync-upstream refresh-patches

all: binaries

fetch:
	@if [ ! -d "$(TAILSCALE_DIR)/.git" ]; then \
		git clone --depth 1 --branch "$(TAILSCALE_REF)" https://github.com/tailscale/tailscale.git "$(TAILSCALE_DIR)"; \
	else \
		cur_ref="$$(git -C "$(TAILSCALE_DIR)" describe --tags --exact-match HEAD 2>/dev/null || true)"; \
		if [ "$$cur_ref" != "$(TAILSCALE_REF)" ]; then \
			echo "[*] Switching vendor/tailscale: $${cur_ref:-unknown} -> $(TAILSCALE_REF)"; \
			git -C "$(TAILSCALE_DIR)" reset --hard HEAD >/dev/null; \
			git -C "$(TAILSCALE_DIR)" clean -fd >/dev/null; \
			git -C "$(TAILSCALE_DIR)" fetch --depth 1 origin "refs/tags/$(TAILSCALE_REF):refs/tags/$(TAILSCALE_REF)"; \
			git -C "$(TAILSCALE_DIR)" checkout -f "$(TAILSCALE_REF)"; \
			rm -f "$(PATCH_STAMP)"; \
		fi; \
	fi

check-upstream:
	@./scripts/sync-upstream.sh --check

sync-upstream:
	@./scripts/sync-upstream.sh $(if $(REF),$(REF),)

refresh-patches:
	@./scripts/sync-upstream.sh --refresh

$(PATCH_STAMP): $(PATCH_FILES) | $(BUILD_DIR)
	@$(MAKE) fetch
	@for p in patches/*.patch; do \
		[ -f "$$p" ] || continue; \
		if git -C "$(TAILSCALE_DIR)" apply --reverse --check "$(CURDIR)/$$p" >/dev/null 2>&1; then \
			echo "[*] Patch already applied: $$p"; \
		else \
			echo "[*] Applying patch: $$p"; \
			git -C "$(TAILSCALE_DIR)" apply "$(CURDIR)/$$p"; \
		fi; \
	done
	@touch $@

patch: $(PATCH_STAMP)

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

$(TAILSCALED_BIN): $(PATCH_STAMP) | $(BUILD_DIR)
	@echo "[*] Building trimmed tailscaled ($(TAILSCALE_REF), iOS $(ARCH))..."
	cd "$(TAILSCALE_DIR)" && $(GO_IOS_ENV) $(GO) build -trimpath -tags "$(TS_OMIT_TAGS)" -ldflags="-s -w" -o "$(CURDIR)/$@" ./cmd/tailscaled

$(TAILSCALE_BIN): $(PATCH_STAMP) | $(BUILD_DIR)
	@echo "[*] Building trimmed tailscale CLI ($(TAILSCALE_REF), iOS $(ARCH))..."
	cd "$(TAILSCALE_DIR)" && $(GO_IOS_ENV) $(GO) build -trimpath -tags "$(TS_OMIT_TAGS)" -ldflags="-s -w" -o "$(CURDIR)/$@" ./cmd/tailscale

$(GUARD_BIN): watchdog/main.c | $(BUILD_DIR)
	@echo "[*] Building tailscale-route-guard (iOS $(ARCH))..."
	$(IOS_CC) -arch $(ARCH) -isysroot "$(SDK)" -miphoneos-version-min=$(IOS_MIN) -O2 -Wall -Wextra -o $@ $<

$(HELPER_BIN): $(HELPER_SRCS) $(HELPER_HDRS) | $(BUILD_DIR)
	@echo "[*] Building taildesk-helper (iOS $(ARCH))..."
	$(IOS_CC) -arch $(ARCH) -isysroot "$(SDK)" -miphoneos-version-min=$(IOS_MIN) -O2 -Wall -Wextra -o $@ $(HELPER_SRCS)

$(APP_BIN): $(APP_SRCS) $(APP_HDRS) app/Info.plist | $(BUILD_DIR)
	@echo "[*] Building TailDesk.app (iOS $(ARCH))..."
	@mkdir -p "$(APP_DIR)"
	$(IOS_CC) -arch $(ARCH) -isysroot "$(SDK)" -miphoneos-version-min=$(APP_IOS_MIN) \
		-fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter \
		-framework Foundation -framework UIKit -framework CoreGraphics -framework CoreImage -framework QuartzCore -framework UniformTypeIdentifiers \
		$(APP_SRCS) -o "$@"
	@cp app/Info.plist "$(APP_DIR)/Info.plist"
	@printf 'APPL????' > "$(APP_DIR)/PkgInfo"
	@python3 scripts/gen-icon.py "$(APP_DIR)"

app: $(APP_BIN)

binaries: $(TAILSCALED_BIN) $(TAILSCALE_BIN) $(GUARD_BIN) $(HELPER_BIN) $(APP_BIN)

deb-rootless:
	./packaging/build-deb.sh rootless

deb-roothide:
	./packaging/build-deb.sh roothide

deb: deb-rootless deb-roothide

clean:
	rm -rf build dist
