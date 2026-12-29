SDK := $(shell xcrun --sdk iphoneos --show-sdk-path)
CC := $(shell xcrun --sdk iphoneos --find clang)
ARCH := arm64
MIN_IOS := 13.0

CFLAGS := -arch $(ARCH) -isysroot $(SDK) -miphoneos-version-min=$(MIN_IOS) -fobjc-arc -O2 -Wall -Isrc
DYLIB_SRCS := src/vip_fishhook.c src/VipConfig.m src/VipHooks.m src/VipCapture.m src/VipNetwork.m src/VipOverlay.m src/VipEntry.m

BUILD_DIR := build
APP_DIR := $(BUILD_DIR)/Payload/VipIosDemo.app

.PHONY: all dylib ipa clean

all: dylib ipa

dylib:
	mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) -dynamiclib -install_name @executable_path/Frameworks/vip_ios.dylib \
		-framework Foundation -framework UIKit -framework CoreGraphics -framework Security -framework AVFoundation -framework MediaPlayer -framework Network \
		$(DYLIB_SRCS) -o $(BUILD_DIR)/vip_ios.dylib
	codesign --force --sign - $(BUILD_DIR)/vip_ios.dylib || true

ipa: dylib
	mkdir -p $(APP_DIR)/Frameworks
	cp $(BUILD_DIR)/vip_ios.dylib $(APP_DIR)/Frameworks/vip_ios.dylib
	cp demo/Info.plist $(APP_DIR)/Info.plist
	cp demo/icons/*.png $(APP_DIR)/
	$(CC) $(CFLAGS) -framework Foundation -framework UIKit -framework WebKit \
		-Wl,-rpath,@executable_path/Frameworks $(APP_DIR)/Frameworks/vip_ios.dylib \
		demo/DemoMain.m -o $(APP_DIR)/VipIosDemo
	codesign --force --sign - $(APP_DIR)/Frameworks/vip_ios.dylib || true
	codesign --force --sign - $(APP_DIR) || true
	cd $(BUILD_DIR) && zip -qry VipIosDemo.ipa Payload
	@echo "Built: $(BUILD_DIR)/vip_ios.dylib and $(BUILD_DIR)/VipIosDemo.ipa"

clean:
	rm -rf $(BUILD_DIR)
