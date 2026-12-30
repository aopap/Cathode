#!/bin/sh
# Compile check with Theos' strictness. Usage: SDK=/path/iPhoneOS11.4.sdk sh tools/check.sh
for f in *.m; do clang -fsyntax-only -arch armv7 -target armv7-apple-ios9.0 -isysroot "$SDK" -fobjc-arc -Wall -Werror "$f" || echo "FAIL $f"; done
