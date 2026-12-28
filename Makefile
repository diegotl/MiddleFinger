APP := build/MiddleFinger.app
# A real identity keeps the access grant across rebuilds; ad-hoc ("-") does not.
# Developer ID comes first, so `make app` and `make dist` builds share one grant.
SIGN_ID ?= $(or $(shell security find-identity -v -p codesigning | awk '/Developer ID Application/ {d = $$2} /Apple Development/ {a = $$2} END {print d ? d : a}'),-)

DIST_ID ?= Developer ID Application
# Saved once with: xcrun notarytool store-credentials MiddleFinger
NOTARY_PROFILE ?= MiddleFinger
ZIP := build/MiddleFinger.zip

.PHONY: app dist notarize test clean

# $(call bundle,executable,codesign arguments)
define bundle
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp Info.plist $(APP)/Contents/
	cp build/icon/Assets.car build/icon/AppIcon.icns Resources/MenuBarIcon*.svg $(APP)/Contents/Resources/
	cp $(1) $(APP)/Contents/MacOS/
	codesign --force $(2) $(APP)
endef

app: build/icon/Assets.car
	swift build -c release
	$(call bundle,.build/release/MiddleFinger,--sign "$(SIGN_ID)")

# A build for other people's Macs: Intel and Apple silicon, signed with a Developer ID.
dist: build/icon/Assets.car
	swift build -c release --arch arm64 --arch x86_64
	$(call bundle,"$$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/MiddleFinger",--options runtime --timestamp --sign "$(DIST_ID)")
	rm -f $(ZIP) && ditto -c -k --keepParent $(APP) $(ZIP)

# Has Apple check the build, so it opens on other Macs without a warning.
notarize: dist
	xcrun notarytool submit $(ZIP) --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple $(APP)
	rm -f $(ZIP) && ditto -c -k --keepParent $(APP) $(ZIP)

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
