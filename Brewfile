# Roam Control local macOS build toolchain dependencies.
# Install with: brew bundle
#
# Note:
# - Xcode 27+ with iOS 27 SDK is required from Apple (not managed by Homebrew).
# - Rust version and iOS cross-compilation targets (aarch64-apple-ios,
#   aarch64-apple-ios-sim) are pinned in Native/RoamPairingFFI/rust-toolchain.toml
#   and managed automatically by rustup.

# Rust toolchain manager (keg-only; ensure rustup's bin directory precedes Homebrew rust)
brew "rustup"

# Readable xcodebuild output formatter for local builds and CI
brew "xcbeautify"
