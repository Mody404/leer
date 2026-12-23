#!/bin/sh
# Builds the document engine for this computer and for the PocketBook, once mupdf.patch is applied to both copies of its source.
P=${LEER_PB:-$HOME/.leer-pb}; F="-DTOFU -DTOFU_CJK -DFZ_ENABLE_JS=0 -DFZ_ENABLE_XPS=0 -DFZ_ENABLE_SVG=1 -DFZ_ENABLE_OFFICE=0 -DFZ_ENABLE_OCR_OUTPUT=0 -DFZ_ENABLE_DOCX_OUTPUT=0 -DFZ_ENABLE_ODT_OUTPUT=0 -DFZ_ENABLE_BARCODE=0 -DFZ_ENABLE_ICC=0"
C="HAVE_X11=no HAVE_GLUT=no HAVE_CURL=no HAVE_OBJCOPY=no HAVE_LIBCRYPTO=no mujs=no tesseract=no barcode=no build=release"
(cd "$P/src/mupdf-1.26.10-source" && make -j5 $C XCFLAGS="$F" libs > "$P/mu-host.log" 2>&1; echo "host $?") &
(cd "$P/src/mupdf-arm" && make -j6 $C OS=pocketbook CC="$P/bin/arm-cc" CXX="$P/bin/arm-c++" AR="$P/bin/arm-ar" RANLIB="$P/bin/arm-ranlib" XCFLAGS="$F" libs > "$P/mu-arm.log" 2>&1; echo "arm $?") &
wait
