export THEOS_PACKAGE_SCHEME = roothide
TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = VCamHide

VCamHide_FILES = Tweak.xm VCamShared.mm VCamSyncServer.mm VCamEngine.mm VCamDCIMPicker.mm VCamOverlay.mm
VCamHide_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -O3
VCamHide_CCFLAGS = -std=c++17 -fobjc-arc -Wno-deprecated-declarations -O3
VCamHide_FRAMEWORKS = UIKit Foundation AVFoundation CoreMedia CoreVideo CoreImage ImageIO QuartzCore PhotosUI Photos UniformTypeIdentifiers

SUBPROJECTS += App

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
