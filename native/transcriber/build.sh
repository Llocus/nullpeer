#!/usr/bin/env bash
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${WHISPER_SRC:?set WHISPER_SRC to the whisper.cpp folder}"
ndk="${ANDROID_NDK_HOME:-$HOME/Android/Sdk/ndk/28.2.13676358}"
jobs="$(nproc)"

case "${1:-}" in
  linux)
    cmake -S "$here" -B "$here/build/linux" -DWHISPER_SRC="$WHISPER_SRC" -DCMAKE_BUILD_TYPE=Release > /dev/null
    cmake --build "$here/build/linux" -j"$jobs" > /dev/null
    mkdir -p "$here/../../linux/libs"
    cp "$here/build/linux/libnullpeer_transcriber.so" "$here/../../linux/libs/"
    echo "linux: $(du -h "$here/../../linux/libs/libnullpeer_transcriber.so" | cut -f1)"
    ;;
  android)
    target="$here/../../android/app/src/main/jniLibs"
    for abi in arm64-v8a armeabi-v7a x86_64; do
      cmake -S "$here" -B "$here/build/android-$abi" \
        -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
        -DANDROID_ABI="$abi" -DANDROID_PLATFORM=android-24 -DANDROID_STL=c++_static \
        -DWHISPER_SRC="$WHISPER_SRC" -DCMAKE_BUILD_TYPE=Release > /dev/null
      cmake --build "$here/build/android-$abi" -j"$jobs" > /dev/null
      mkdir -p "$target/$abi"
      cp "$here/build/android-$abi/libnullpeer_transcriber.so" "$target/$abi/"
      "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip" --strip-unneeded "$target/$abi/libnullpeer_transcriber.so"
      echo "$abi: $(du -h "$target/$abi/libnullpeer_transcriber.so" | cut -f1)"
    done
    ;;
  *)
    echo "usage: build.sh linux|android"
    exit 1
    ;;
esac
