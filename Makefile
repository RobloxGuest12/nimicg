THEOS ?= /home/pixel/theos

TARGET := iphone:clang:9.3:9.0
ARCHS = arm64

# Package requirement: gzip-compressed .deb (Theos default would be lzma).
THEOS_PLATFORM_DEB_COMPRESSION_TYPE = gzip

# AGENTS.md: rootless packaging initially (/var/jb prefix, iphoneos-arm64).
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Nimicg

Nimicg_FILES = Tweak.x
Nimicg_CFLAGS = -fobjc-arc
Nimicg_FRAMEWORKS = UIKit AVFoundation CoreGraphics

# The tweak links against the iOS runtime as a dynamically-bound library, so
# unresolved (externally provided) symbols are allowed and resolved at load time.
Nimicg_LDFLAGS = -L/tmp/opencode -F/tmp/opencode -framework System -lSystem -undefined dynamic_lookup

# Reload SpringBoard after install so the overlay is picked up.
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
