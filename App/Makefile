TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = VCamHide

VCamHide_FILES = main.m AppDelegate.m MainViewController.mm ../VCamShared.mm ../VCamDCIMPicker.mm
VCamHide_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -O2 -I..
VCamHide_CCFLAGS = -std=c++17 -fobjc-arc -Wno-deprecated-declarations -O2 -I..
VCamHide_FRAMEWORKS = UIKit Foundation AVFoundation CoreMedia CoreVideo CoreImage ImageIO PhotosUI Photos UniformTypeIdentifiers
VCamHide_CODESIGN_FLAGS = -Sentitlements.plist
VCamHide_INSTALL_PATH = /Applications

include $(THEOS_MAKE_PATH)/application.mk
