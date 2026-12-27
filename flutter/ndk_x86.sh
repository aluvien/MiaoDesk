#!/usr/bin/env bash

#
# Fix OpenSSL build with Android NDK clang on 32-bit architectures
#

export CFLAGS="-DBROKEN_CLANG_ATOMICS"
export CXXFLAGS="-DBROKEN_CLANG_ATOMICS"

python3 "$(dirname "$0")/../res/prepare-miaodesk-id.py" || exit 1
cargo ndk --platform 21 --target i686-linux-android build --locked --release --features flutter
