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
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
INSTALLED := /Applications/$(NAME).app

# A stable identity keeps the Screen Recording grant across rebuilds; ad-hoc signatures change every build.
# Pinned because the keychain holds two Apple Development certificates and the grant is tied to the leaf's CN.
SIGN_IDENTITY ?= 2D61003594AAC15B8FAAEFB3FF99F79B019F2A1F

.PHONY: all app run stop install zip clean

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

zip: app
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)
	@echo "$(ZIP): $$(stat -f %z $(ZIP)) bytes"

# The release bundle ID is the login item, so running it any other way leaves /Applications stale.
ifeq ($(VARIANT),dev)
run: app stop
	open $(APP)
else
run: install
endif

stop:
	-pkill -x $(NAME)
	@for i in $$(seq 50); do pgrep -x $(NAME) >/dev/null || break; sleep 0.1; done

install: app stop
	if [ -e $(INSTALLED) ]; then $(LSREGISTER) -u $(INSTALLED); /usr/bin/trash $(INSTALLED); fi
	ditto $(APP) $(INSTALLED)
	$(LSREGISTER) -u $(APP)
	$(LSREGISTER) -f $(INSTALLED)
	open $(INSTALLED)

clean:
	rm -rf .build build
