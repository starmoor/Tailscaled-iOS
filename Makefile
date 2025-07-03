# tailscale-ios — Resident Tailscale daemon & route guard for jailbroken iOS
#
# Defaults to Theos iPhoneOS16.5 SDK. Override via:
#   make SDK=/path/to/iPhoneOS.sdk

SDK           ?= $(HOME)/theos/sdks/iPhoneOS16.5.sdk
IOS_MIN       ?= 15.0
ARCH          ?= arm64
IOS_CC        ?= /usr/bin/clang
GO            ?= go
TAILSCALE_REF ?= v1.106.5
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
	ts_omit_ssh \
	ts_omit_synology \
	ts_omit_syspolicy \
	ts_omit_systray \
	ts_omit_taildrop \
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

.PHONY: all fetch patch binaries deb-rootless deb-roothide deb clean

all: binaries

fetch:
	@if [ ! -d "$(TAILSCALE_DIR)/.git" ]; then \
		git clone --depth 1 --branch $(TAILSCALE_REF) https://github.com/tailscale/tailscale.git "$(TAILSCALE_DIR)"; \
	fi

patch: fetch
	@for p in patches/*.patch; do \
		[ -f "$$p" ] || continue; \
		if git -C "$(TAILSCALE_DIR)" apply --reverse --check "$(CURDIR)/$$p" >/dev/null 2>&1; then \
			echo "[*] Patch already applied: $$p"; \
		else \
			echo "[*] Applying patch: $$p"; \
			git -C "$(TAILSCALE_DIR)" apply "$(CURDIR)/$$p"; \
		fi; \
	done

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

$(TAILSCALED_BIN): patch | $(BUILD_DIR)
	@echo "[*] Building trimmed tailscaled ($(TAILSCALE_REF), iOS $(ARCH))..."
	cd "$(TAILSCALE_DIR)" && $(GO_IOS_ENV) $(GO) build -trimpath -tags "$(TS_OMIT_TAGS)" -ldflags="-s -w" -o "$(CURDIR)/$@" ./cmd/tailscaled

$(TAILSCALE_BIN): patch | $(BUILD_DIR)
	@echo "[*] Building trimmed tailscale CLI ($(TAILSCALE_REF), iOS $(ARCH))..."
	cd "$(TAILSCALE_DIR)" && $(GO_IOS_ENV) $(GO) build -trimpath -tags "$(TS_OMIT_TAGS)" -ldflags="-s -w" -o "$(CURDIR)/$@" ./cmd/tailscale

$(GUARD_BIN): watchdog/main.c | $(BUILD_DIR)
	@echo "[*] Building tailscale-route-guard (iOS $(ARCH))..."
	$(IOS_CC) -arch $(ARCH) -isysroot "$(SDK)" -miphoneos-version-min=$(IOS_MIN) -O2 -Wall -Wextra -o $@ $<

binaries: $(TAILSCALED_BIN) $(TAILSCALE_BIN) $(GUARD_BIN)

deb-rootless:
	./packaging/build-deb.sh rootless

deb-roothide:
	./packaging/build-deb.sh roothide

deb: deb-rootless deb-roothide

clean:
	rm -rf build dist
