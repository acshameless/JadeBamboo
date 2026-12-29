APP_NAME := JadeBamboo
BIN_TARGET := VoiceInput
BUNDLE_ID := com.voiceinput.app
BUILD_DIR := build
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS_DIR := $(APP_BUNDLE)/Contents
MACOS_DIR := $(CONTENTS_DIR)/MacOS
RESOURCES_DIR := $(CONTENTS_DIR)/Resources
INSTALL_DIR := /Applications
CODESIGN_IDENTITY ?= -

SWIFT_BUILD_DIR := .build/release
EXECUTABLE := $(SWIFT_BUILD_DIR)/$(BIN_TARGET)

.PHONY: all build run install uninstall clean test

all: build

build:
	swift build -c release
	@rm -rf "$(APP_BUNDLE)"
	@mkdir -p "$(MACOS_DIR)" "$(RESOURCES_DIR)"
	@cp "$(EXECUTABLE)" "$(MACOS_DIR)/$(APP_NAME)"
	@cp Resources/Info.plist "$(CONTENTS_DIR)/Info.plist"
	@GIT_SHA=$$(git rev-parse --short HEAD 2>/dev/null || echo dev); \
		BUILD_NUM=$$(git rev-list --count HEAD 2>/dev/null || echo 1); \
		/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $$BUILD_NUM" "$(CONTENTS_DIR)/Info.plist" 2>/dev/null || true; \
		/usr/libexec/PlistBuddy -c "Set :CFBundleGitCommit $$GIT_SHA" "$(CONTENTS_DIR)/Info.plist" 2>/dev/null || \
		/usr/libexec/PlistBuddy -c "Add :CFBundleGitCommit string $$GIT_SHA" "$(CONTENTS_DIR)/Info.plist"
	@cp Resources/AppIcon.icns "$(RESOURCES_DIR)/AppIcon.icns"
	@if [ -d Resources/Bars ]; then cp -R Resources/Bars "$(RESOURCES_DIR)/Bars"; fi
	@for dir in Resources/*.lproj; do if [ -d "$$dir" ]; then cp -R "$$dir" "$(RESOURCES_DIR)/"; fi; done
	@cp LICENSE "$(RESOURCES_DIR)/LICENSE"
	@if [ -f THIRD_PARTY_NOTICES.md ]; then cp THIRD_PARTY_NOTICES.md "$(RESOURCES_DIR)/THIRD_PARTY_NOTICES.md"; fi
	@chmod +x "$(MACOS_DIR)/$(APP_NAME)"
	codesign --force --deep --sign "$(CODESIGN_IDENTITY)" \
		--identifier "$(BUNDLE_ID)" \
		--entitlements Resources/VoiceInput.entitlements \
		"$(APP_BUNDLE)"
	@echo "Built and signed $(APP_BUNDLE)"

run: build
	@pkill -x "$(APP_NAME)" 2>/dev/null || true
	@pkill -x "VoiceInput" 2>/dev/null || true
	open "$(APP_BUNDLE)"

install: build
	@pkill -x "$(APP_NAME)" 2>/dev/null || true
	@pkill -x "VoiceInput" 2>/dev/null || true
	@STAGED="$(INSTALL_DIR)/.$(APP_NAME).app.new"; \
		BACKUP="$(INSTALL_DIR)/.$(APP_NAME).app.prev"; \
		rm -rf "$$STAGED" "$$BACKUP"; \
		cp -R "$(APP_BUNDLE)" "$$STAGED"; \
		if [ -d "$(INSTALL_DIR)/$(APP_NAME).app" ]; then mv "$(INSTALL_DIR)/$(APP_NAME).app" "$$BACKUP"; fi; \
		if mv "$$STAGED" "$(INSTALL_DIR)/$(APP_NAME).app"; then \
			rm -rf "$$BACKUP" "$(INSTALL_DIR)/VoiceInput.app"; \
		else \
			rm -rf "$$STAGED"; \
			if [ -d "$$BACKUP" ]; then mv "$$BACKUP" "$(INSTALL_DIR)/$(APP_NAME).app"; fi; \
			exit 1; \
		fi
	@echo "Installed to $(INSTALL_DIR)/$(APP_NAME).app"

uninstall:
	bash uninstall.sh

test:
	swift test

clean:
	swift package clean
	rm -rf "$(BUILD_DIR)" .build
