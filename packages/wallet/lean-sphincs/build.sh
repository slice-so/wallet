#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
cargo_cache=${CARGO_HOME:-"$HOME/.cargo"}
target_dir=${CARGO_TARGET_DIR:-"$PWD/target"}
# Rust embeds dependency paths in panic locations, even in a stripped wasm.
CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$cargo_cache=/cargo" \
  cargo build --locked --release --target-dir "$target_dir" --target wasm32-unknown-unknown
cp "$target_dir/wasm32-unknown-unknown/release/slice_id_lean_sphincs.wasm" signer.wasm
bun ../scripts/generate-lean-sphincs-wasm.ts
