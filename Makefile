export ARCHS = armv7
export TARGET = iphone:clang:11.4:9.0
INSTALL_TARGET_PROCESSES = Cathode

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Cathode
Cathode_FILES = $(wildcard *.m) $(wildcard lzma/*.c)
Cathode_LIBRARIES = z
# the LZMA SDK is built as it is, without warnings
$(foreach f,$(wildcard lzma/*.c),$(eval $(f)_CFLAGS = -w -DZ7_DECL_Int32_AS_long))
Cathode_FRAMEWORKS = UIKit Foundation GLKit OpenGLES AVFoundation AudioToolbox QuartzCore CoreGraphics WebKit ImageIO GameController Accelerate
Cathode_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
Cathode_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
