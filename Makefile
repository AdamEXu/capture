APP := build/capture.app
ZIP := build/capture.zip
SWIFT_BUILD := swift build -c release --arch arm64
ICON := Support/capture.icon
ICON_OUT := build/icon
CARSTRIP := build/tools/carstrip
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

.PHONY: all app run stop zip clean

all: app

$(CARSTRIP): Support/carstrip.swift
	mkdir -p $(@D)
	swiftc -O -o $@ $<

app: $(CARSTRIP)
	$(SWIFT_BUILD)
	rm -rf $(APP) $(ICON_OUT)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources $(ICON_OUT)
	xcrun actool $(ICON) --compile $(ICON_OUT) --platform macosx --minimum-deployment-target 26 \
		--app-icon capture --output-partial-info-plist $(ICON_OUT)/partial.plist --errors --warnings >/dev/null
	$(CARSTRIP) $(ICON_OUT)/Assets.car
	cp $(ICON_OUT)/Assets.car $(APP)/Contents/Resources/Assets.car
	cp Support/Info.plist $(APP)/Contents/Info.plist
	plutil -replace CFBundleIconName -string "$$(plutil -extract CFBundleIconName raw $(ICON_OUT)/partial.plist)" $(APP)/Contents/Info.plist
	cp "$$($(SWIFT_BUILD) --show-bin-path)/capture" $(APP)/Contents/MacOS/capture
	strip -x $(APP)/Contents/MacOS/capture
	codesign --force --sign - $(APP)
	$(LSREGISTER) -f $(APP)

zip: app
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)
	@echo "$(ZIP): $$(stat -f %z $(ZIP)) bytes"

run: app
	-pkill -x capture
	open $(APP)

stop:
	-pkill -x capture

clean:
	rm -rf .build build
