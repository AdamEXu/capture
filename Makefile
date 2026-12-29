VARIANT ?= release
ifeq ($(VARIANT),dev)
NAME := capture-dev
BUNDLE_ID := com.adamxu.capture.dev
else
NAME := capture
BUNDLE_ID := com.adamxu.capture
endif

APP := build/$(NAME).app
ZIP := build/$(NAME).zip
SWIFT_BUILD := swift build -c release --arch arm64
ICON := Support/capture.icon
ICON_OUT := build/icon
CARSTRIP := build/tools/carstrip
BENCH := build/tools/bench
BENCH_CSV := Support/bench.csv
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
INSTALLED := /Applications/$(NAME).app

# LaunchServices can refuse with error -600 for a moment after the old copy exits.
define launch
@for i in $$(seq 20); do open $(1) 2>/dev/null && exit 0; sleep 0.25; done; open $(1)
endef

# A stable identity keeps the Screen Recording grant across rebuilds; ad-hoc signatures change every build.
SIGN_IDENTITY ?= $(or $(shell security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development/ {print $$2; exit}'),-)

.PHONY: all app test bench run stop install zip clean

all: app

$(CARSTRIP): Support/carstrip.swift
	mkdir -p $(@D)
	swiftc -O -o $@ $<

# actool hands its paths to a shared daemon, which resolves relative ones against whichever checkout started it.
app: $(CARSTRIP)
	$(SWIFT_BUILD)
	rm -rf $(APP) $(ICON_OUT)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources $(ICON_OUT)
	xcrun actool $(abspath $(ICON)) --compile $(abspath $(ICON_OUT)) --platform macosx --minimum-deployment-target 26 \
		--app-icon capture --output-partial-info-plist $(abspath $(ICON_OUT))/partial.plist --errors --warnings >/dev/null
	$(CARSTRIP) $(ICON_OUT)/Assets.car
	cp $(ICON_OUT)/Assets.car $(APP)/Contents/Resources/Assets.car
	cp Support/Info.plist $(APP)/Contents/Info.plist
	plutil -replace CFBundleIconName -string "$$(plutil -extract CFBundleIconName raw $(ICON_OUT)/partial.plist)" $(APP)/Contents/Info.plist
	plutil -replace CFBundleExecutable -string $(NAME) $(APP)/Contents/Info.plist
	plutil -replace CFBundleIdentifier -string $(BUNDLE_ID) $(APP)/Contents/Info.plist
	plutil -replace CFBundleName -string $(NAME) $(APP)/Contents/Info.plist
	plutil -replace CFBundleDisplayName -string $(NAME) $(APP)/Contents/Info.plist
	cp "$$($(SWIFT_BUILD) --show-bin-path)/capture" $(APP)/Contents/MacOS/$(NAME)
	strip -x $(APP)/Contents/MacOS/$(NAME)
	mkdir -p $(APP)/Contents/Frameworks
	cp "$$($(SWIFT_BUILD) --show-bin-path)/libCaptureKit.dylib" $(APP)/Contents/Frameworks/libCaptureKit.dylib
	strip -x $(APP)/Contents/Frameworks/libCaptureKit.dylib
	codesign --force --timestamp=none --sign "$(SIGN_IDENTITY)" $(APP)/Contents/Frameworks/libCaptureKit.dylib
	codesign --force --timestamp=none --sign "$(SIGN_IDENTITY)" $(APP)
	$(LSREGISTER) -f $(APP)

test:
	swift test --arch arm64

$(BENCH): Support/bench.swift
	mkdir -p $(@D)
	swiftc -O -o $@ $<

bench: app $(BENCH)
	$(BENCH) $(APP) "$$(git describe --always --dirty)" $(BENCH_CSV)

zip: app
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)
	@echo "$(ZIP): $$(stat -f %z $(ZIP)) bytes"

run: app stop
	$(call launch,$(APP))

stop:
	-pkill -x $(NAME)
	@for i in $$(seq 50); do pgrep -x $(NAME) >/dev/null || break; sleep 0.1; done

install: app stop
	if [ -e $(INSTALLED) ]; then /usr/bin/trash $(INSTALLED); fi
	ditto $(APP) $(INSTALLED)
	$(LSREGISTER) -f $(INSTALLED)
	$(call launch,$(INSTALLED))

clean:
	rm -rf .build build
