#!/bin/bash
# The very file that goes on the PocketBook, on this computer: emulado/corre.sh <home> < script     (e ms, t x y, k key, f picture.pgm)
# Needs $LEER_PB/emu: qemu-arm-static in q/, Debian's armel libc6 and libgcc-s1 in l/.
P=${LEER_PB:-$HOME/.leer-pb}; E=$P/emu; D=$(dirname "$0")
[ $E/libinkview.so -nt $D/inkview.c ] || $P/bin/arm-cc -shared -fPIC -O2 $D/inkview.c -o $E/libinkview.so || exit 1
LEER_CASA=${1:?home} QEMU_LD_PREFIX=$E/l exec $E/q/usr/bin/qemu-arm-static -E LD_LIBRARY_PATH=$E:$E/l/lib/arm-linux-gnueabi $P/build/arm/Solapa.app
