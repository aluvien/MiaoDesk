#!/usr/bin/env bash
python3 "$(dirname "$0")/../res/prepare-miaodesk-id.py" || exit 1
cargo build --locked --features flutter,hwcodec --release --target aarch64-apple-ios --lib
