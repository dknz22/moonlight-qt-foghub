#!/bin/bash
# Run from the client root in CI. Use the same build scripts and order as
# moonlight-qt-deps v22, changing only the deployment target.
set -euo pipefail
export MACOS_MIN=12.0
root=$PWD
grep -qx 'TAG = "v22"' setup-deps.py || {
  echo "Review the Legacy dependency pin against setup-deps.py" >&2
  exit 1
}
cd build/legacy-deps
mkdir -p build/{SDL,sdl2-compat,SDL_ttf,openssl,libplacebo,dav1d,FFmpeg,opus,discord-rpc}
(cd build/SDL && ../../build-sdl.sh)
(cd build/sdl2-compat && ../../build-sdl2-compat.sh)
(cd build/SDL_ttf && ../../build-sdl-ttf.sh)
(cd build && ../build-openssl.sh x64 darwin64-x86_64-cc)
(cd build && ../build-openssl.sh arm64 darwin64-arm64-cc)
(cd libplacebo && ../build-libplacebo-macos.sh)
(cd build/dav1d && ../../build-dav1d.sh)
(cd build && ../build-ffmpeg-macos.sh x64 x86_64)
(cd build && ../build-ffmpeg-macos.sh arm64 arm64)
(cd build/opus && ../../build-opus.sh x64 x86_64)
(cd build/opus && ../../build-opus.sh arm64 arm64)
(cd build/discord-rpc && ../../build-discord-rpc.sh x64 x86_64)
(cd build/discord-rpc && ../../build-discord-rpc.sh arm64 arm64)
./archive.sh
mkdir -p "$root/libs/mac"
cp -R output/. "$root/libs/mac/"
