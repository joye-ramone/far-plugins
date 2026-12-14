#!/bin/sh
# Build VisualCompare for Far 3 x64 with Free Pascal 3.2.2 (no Delphi needed).
# usage: sh VisualCompare/build-x64-fpc.sh [output dir]   (default ../Bin3x64/VisComp, relative to VisualCompare)
# Needs FPC 3.2.2 for Windows (win32 + win64 package), e.g. winget install FreePascal.FreePascalCompiler.
set -eu
FPCDIR=${FPCDIR:-/c/FPC/3.2.2}
export PATH="$FPCDIR/bin/i386-win32:$PATH"
cd "$(dirname "$0")"
out=${1:-../Bin3x64/VisComp}
mkdir -p "$out/units"
windres -D Far3 -D x64 -i VisCompW.rc -O res -o VisCompW.res
MSYS2_ARG_CONV_EXCL='*' ppcrossx64 -n @../MixLib/fpc.cfg -Twin64 -dFar3 \
    -Fi../MixLib -Fu../FarHints -Fu../FarAPI -Fu../FarLib \
    -Fu../MixLib -Fu../MixLib/Win -Fu../MixLib/FPC \
    "-Fu$(cygpath -m "$FPCDIR")/units/x86_64-win64/*" "-FU$out/units" "-FE$out" VisComp.dpr
/usr/bin/cp Doc/*.lng Doc/*.hlf Doc/History.txt Doc/file_id.diz "$out/"
echo "built $out/VisComp.dll"
