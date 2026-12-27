#!/usr/bin/env bash
python3 "$(dirname "$0")/../res/prepare-miaodesk-id.py" || exit 1
cargo build --locked --features flutter --release --target x86_64-apple-ios --lib
