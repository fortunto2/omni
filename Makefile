# Omni: an always-on voice notebook from an Omi-firmware wearable, local on the Mac
APP := build/Omni.app
# a stable identity keeps the Bluetooth/microphone permission across rebuilds (ad-hoc "-" asks again every build)
SIGN ?= $(shell security find-identity -v -p codesigning | awk '/Apple Development/{print $$2; exit}')
.PHONY: test cli app install run flash

test:            ## unit tests
	swift test

cli:             ## the omni CLI (release) into build/
	swift build -c release --product omni
	mkdir -p build && cp .build/release/omni build/omni

app:             ## the .app bundle into build/
	swift build -c release --product OmniApp
	mkdir -p "$(APP)/Contents/MacOS"
	cp .build/release/OmniApp "$(APP)/Contents/MacOS/Omni"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	codesign --force --sign "$(or $(SIGN),-)" "$(APP)"

install: app cli ## the app into ~/Applications, the CLI into ~/.local/bin
	mkdir -p ~/Applications ~/.local/bin
	ditto "$(APP)" ~/Applications/Omni.app
	cp build/omni ~/.local/bin/omni

run: install
	open ~/Applications/Omni.app

flash:           ## Omi DK1 firmware onto a XIAO nRF52840 Sense over USB
	sh firmware/flash.sh
