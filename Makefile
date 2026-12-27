# AppLog - plain logging dylib for sideloaded iOS apps.
# Builds an unsigned arm64 Mach-O dylib with the iPhoneOS SDK.

APP_NAME  := AppLog
BUILD_DIR := build
OUT       := $(BUILD_DIR)/$(APP_NAME).dylib

SDK    := $(shell xcrun --sdk iphoneos --show-sdk-path)
CC     := xcrun --sdk iphoneos clang
MIN_IOS := 15.0

SRC := Sources/AppLog.m Sources/AppLogCrash.m Sources/AppLogHooks.m Sources/AppLogOverlay.m
HDR := Sources/AppLog.h

CFLAGS := -arch arm64 -miphoneos-version-min=$(MIN_IOS) -isysroot $(SDK) \
          -fobjc-arc -O2 -Wall -Wno-deprecated-declarations

LDFLAGS := -arch arm64 -miphoneos-version-min=$(MIN_IOS) -isysroot $(SDK) \
           -dynamiclib -install_name @executable_path/$(APP_NAME).dylib \
           -framework Foundation -framework UIKit -framework CoreFoundation \
           -Wl,-dead_strip

.PHONY: all clean verify

all: $(OUT)

$(OUT): $(SRC) $(HDR)
	@mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) $(SRC) $(LDFLAGS) -o $(OUT)
	@echo "Built $(OUT)"

verify: $(OUT)
	file $(OUT)
	lipo -info $(OUT)
	otool -L $(OUT)
	otool -hv $(OUT)
	otool -l $(OUT) | grep -A4 LC_BUILD_VERSION || true
	otool -l $(OUT) | grep -A3 LC_ID_DYLIB || true
	nm -gU $(OUT) | sed -n '1,80p'

clean:
	rm -rf $(BUILD_DIR)
