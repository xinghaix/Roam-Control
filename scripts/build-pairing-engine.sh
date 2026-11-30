#!/bin/zsh
set -euo pipefail

FORCE_REBUILD=0
for arg in "$@"; do
    case "${arg}" in
        --force|-f)
            FORCE_REBUILD=1
            ;;
        *)
            print -u2 "Usage: $0 [--force]"
            exit 2
            ;;
    esac
done

SCRIPT_DIR="${0:A:h}"
PROJECT_ROOT="${SCRIPT_DIR:h}"
PACKAGE_DIR="${PROJECT_ROOT}/Native/RoamPairingFFI"
BUILD_DIR="${TMPDIR:-/tmp}/roamcontrol-pairing-build"
STAGING_OUTPUT_DIR="${BUILD_DIR}/RoamPairingFFI.xcframework"
OUTPUT_DIR="${PROJECT_ROOT}/Frameworks/RoamPairingFFI.xcframework"
LOCAL_TOOLCHAIN_ROOT="${PROJECT_ROOT:h:h}/.toolchains"

if [[ -x "${LOCAL_TOOLCHAIN_ROOT}/cargo/bin/cargo" ]]; then
    CARGO_BIN="${LOCAL_TOOLCHAIN_ROOT}/cargo/bin/cargo"
    export CARGO_HOME="${LOCAL_TOOLCHAIN_ROOT}/cargo"
    export RUSTUP_HOME="${LOCAL_TOOLCHAIN_ROOT}/rustup"
elif [[ -x "${CARGO_HOME:-${HOME}/.cargo}/bin/cargo" ]]; then
    CARGO_BIN="${CARGO_HOME:-${HOME}/.cargo}/bin/cargo"
elif [[ -x "/opt/homebrew/opt/rustup/bin/cargo" ]]; then
    CARGO_BIN="/opt/homebrew/opt/rustup/bin/cargo"
elif [[ -x "/usr/local/opt/rustup/bin/cargo" ]]; then
    CARGO_BIN="/usr/local/opt/rustup/bin/cargo"
elif command -v cargo >/dev/null 2>&1; then
    CARGO_BIN="$(command -v cargo)"
else
    print -u2 "Rust is required. Install rustup (brew bundle), then run this script again."
    exit 1
fi

export PATH="${CARGO_BIN:h}:${PATH}"

if [[ -n "${DEVELOPER_DIR:-}" && -d "${DEVELOPER_DIR}" ]]; then
    export DEVELOPER_DIR
elif SELECTED_DEV_DIR="$(xcode-select -p 2>/dev/null)" && [[ -d "${SELECTED_DEV_DIR}" ]]; then
    export DEVELOPER_DIR="${SELECTED_DEV_DIR}"
elif [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
else
    export DEVELOPER_DIR="/Applications/Xcode-beta.app/Contents/Developer"
fi

export CARGO_TARGET_DIR="${BUILD_DIR}/target"

if [[ -e "${OUTPUT_DIR}" && "${FORCE_REBUILD}" -ne 1 ]]; then
    print -u2 "${OUTPUT_DIR} already exists. Move it aside or pass --force before rebuilding."
    exit 1
fi

mkdir -p "${BUILD_DIR}" "${PROJECT_ROOT}/Frameworks"
rm -rf "${STAGING_OUTPUT_DIR}"

"${CARGO_BIN}" build \
    --manifest-path "${PACKAGE_DIR}/Cargo.toml" \
    --release \
    --target aarch64-apple-ios

"${CARGO_BIN}" build \
    --manifest-path "${PACKAGE_DIR}/Cargo.toml" \
    --release \
    --target aarch64-apple-ios-sim

"${DEVELOPER_DIR}/usr/bin/xcodebuild" -create-xcframework \
    -library "${CARGO_TARGET_DIR}/aarch64-apple-ios/release/libroam_pairing_ffi.a" \
    -headers "${PACKAGE_DIR}/include" \
    -library "${CARGO_TARGET_DIR}/aarch64-apple-ios-sim/release/libroam_pairing_ffi.a" \
    -headers "${PACKAGE_DIR}/include" \
    -output "${STAGING_OUTPUT_DIR}"

if [[ -e "${OUTPUT_DIR}" ]]; then
    rm -rf "${OUTPUT_DIR}"
fi
mv "${STAGING_OUTPUT_DIR}" "${OUTPUT_DIR}"

print "Built ${OUTPUT_DIR}"
