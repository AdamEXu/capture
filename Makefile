APP := build/capture.app
BIN := .build/release/capture
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

.PHONY: all app run stop clean

all: app

app:
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp Support/Info.plist $(APP)/Contents/Info.plist
	cp $(BIN) $(APP)/Contents/MacOS/capture
	strip -x $(APP)/Contents/MacOS/capture
	codesign --force --sign - $(APP)
	$(LSREGISTER) -f $(APP)

run: app
	-pkill -x capture
	open $(APP)

stop:
	-pkill -x capture

clean:
	rm -rf .build build
