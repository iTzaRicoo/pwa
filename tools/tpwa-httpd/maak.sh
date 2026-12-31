#!/bin/bash
# maak.sh: bouwt public/bin/tpwa-httpd-armv5 (Toon 1) en -armv7 (Toon 2). Nodig: de cross-compilers uit de README van FreeToon, in TC_ROOT.
# Dynamisch gelinkt: de Toon heeft zelf glibc. Er mag niets in zitten dat nieuwer is dan die (Toon 1: 2.21, Toon 2: 2.19).
set -e; cd "$(dirname "$0")"; T=${TC_ROOT:?zet TC_ROOT}; U=../../public/bin; mkdir -p $U; W="-Os -Wall -Wextra -Wno-misleading-indentation -ffunction-sections -Wl,--gc-sections -s"
$T/toon1-toolchain/bin/arm-linux-gcc $W -march=armv5te -marm -mfloat-abi=soft -o $U/tpwa-httpd-armv5 tpwa-httpd.c
$T/linaro/bin/arm-linux-gnueabihf-gcc $W -o $U/tpwa-httpd-armv7 tpwa-httpd.c
for f in armv5 armv7; do $T/linaro/bin/arm-linux-gnueabihf-readelf --dyn-syms $U/tpwa-httpd-$f | grep -oE 'GLIBC_[0-9.]+' | sort -uV | tr '\n' ' '; echo "$f"; done
cd $U; sha256sum tpwa-httpd-armv5 tpwa-httpd-armv7 > tpwa-httpd.sha256; chmod 755 tpwa-httpd-arm*; ls -la
