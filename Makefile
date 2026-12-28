APP := build/MiddleFinger.app
# A real identity keeps the Accessibility grant across rebuilds; ad-hoc ("-") does not.
SIGN_ID ?= $(or $(shell security find-identity -v -p codesigning | awk '/Apple Development/ {print $$2; exit}'),-)

.PHONY: app test clean

app: build/icon/Assets.car
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp Info.plist $(APP)/Contents/
	cp build/icon/Assets.car build/icon/AppIcon.icns Resources/MenuBarIcon*.svg $(APP)/Contents/Resources/
	cp .build/release/MiddleFinger $(APP)/Contents/MacOS/
	codesign --force --sign "$(SIGN_ID)" $(APP)

# Compiles the Icon Composer file; AppIcon.icns is the fallback for macOS versions before 26. Needs Xcode.
build/icon/Assets.car: $(shell find Resources/AppIcon.icon -type f)
	rm -rf build/icon && mkdir -p build/icon
	xcrun actool Resources/AppIcon.icon --compile build/icon --app-icon AppIcon --platform macosx \
		--minimum-deployment-target 14.0 --output-partial-info-plist build/icon/partial.plist \
		--output-format human-readable-text --warnings --errors

test:
	swift test

clean:
	rm -rf .build build
