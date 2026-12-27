#!/usr/bin/env bash
python3 "$(dirname "$0")/../res/prepare-miaodesk-id.py" || exit 1
cargo ndk --platform 21 --target armv7-linux-androideabi build --locked --release --features flutter,hwcodec
