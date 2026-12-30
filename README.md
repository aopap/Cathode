# Cathode

PS1 emulator frontend for iOS 9, built with Theos.

License: GPL-2.0 (see LICENSE).

## Core

Uses PCSX ReARMed: https://github.com/libretro/pcsx_rearmed

The base commit is in `core/BASE_COMMIT`, local changes are in
`core/local.patch`, and the changed header is `core/config.h`.

## libretro

The app is a libretro frontend. `libretro_min.h` holds the parts of the
libretro API it uses: https://www.libretro.com
