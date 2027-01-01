#!/bin/bash
# maak.sh [host]: bouwt public/bin/tpwa-hulp-armv5 (Toon 1) en -armv7 (Toon 2), of met 'host' een versie voor deze computer (voor de test).
# Nodig: BearSSL 0.6 uitgepakt in BEARSSL (Debian-pakket bearssl 0.6+dfsg.1, sha256 102a625bd8f6155260867a50c508df8d8c3f796985dd744df1a68e5cd1a79004)
# en voor de Toon de cross-compilers in TC_ROOT, zie ../tpwa-httpd/maak.sh.
set -e; cd "$(dirname "$0")"; B=${BEARSSL:?zet BEARSSL}; S="$B/src"
L="$S/ec/ec_p256_m31.c $S/ec/ec_keygen.c $S/ec/ec_secp256r1.c $S/ec/ec_secp384r1.c $S/ec/ec_secp521r1.c $S/ec/ecdsa_i31_sign_raw.c $S/ec/ecdsa_i31_bits.c $S/rand/hmac_drbg.c $S/mac/hmac.c $S/hash/sha2small.c $S/hash/ghash_ctmul32.c $S/aead/gcm.c $S/symcipher/aes_ct.c $S/symcipher/aes_ct_enc.c $S/symcipher/aes_ct_ctr.c $(ls $S/int/i31_*.c) $S/int/i32_div32.c $S/codec/ccopy.c $(ls $S/codec/dec32be.c $S/codec/enc32be.c $S/codec/dec32le.c $S/codec/enc32le.c)"
W="-Os -Wall -Wextra -Wno-misleading-indentation -ffunction-sections -fdata-sections -Wl,--gc-sections -I$B/inc -I$S"
if [ "$1" = host ]; then ${CC:-gcc} ${SAN:-} $W -o "${2:-tpwa-hulp-host}" tpwa-hulp.c $L; exit; fi
T=${TC_ROOT:?zet TC_ROOT}; U=../../public/bin
$T/toon1-toolchain/bin/arm-linux-gcc $W -s -march=armv5te -marm -mfloat-abi=soft -o $U/tpwa-hulp-armv5 tpwa-hulp.c $L
$T/linaro/bin/arm-linux-gnueabihf-gcc $W -s -o $U/tpwa-hulp-armv7 tpwa-hulp.c $L
for f in armv5 armv7; do $T/linaro/bin/arm-linux-gnueabihf-readelf --dyn-syms $U/tpwa-hulp-$f | grep -oE 'GLIBC_[0-9.]+' | sort -uV | tr '\n' ' '; echo "$f"; done
cd $U; sha256sum tpwa-hulp-armv5 tpwa-hulp-armv7 > tpwa-hulp.sha256; chmod 755 tpwa-hulp-arm*; ls -la
