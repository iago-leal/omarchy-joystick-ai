#!/bin/bash
# Tests or builds the app in the official Swift container, pinned by the digest of its multi-arch index (swift:6.2.4, Ubuntu 24.04).
#   app/build.sh test
#   app/build.sh release [output-file]
# The release workflow runs this same script, so a local build uses the same compiler and flags.
set -euo pipefail
IMAGE="docker.io/library/swift@sha256:27e5cc21c07d96c69772d5ac5051c96fbb5c0ea4732ffcc598f173d8a29e4670"
APP="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-joystick-ai/build"
ENGINE="$(command -v podman || command -v docker)" || { echo "podman or docker is required to build" >&2; exit 1; }
mkdir -p "$CACHE"

in_container() {
  "$ENGINE" run --rm --network none -v "$APP:/src:ro" -v "$CACHE:/build" -w /src "$IMAGE" "$@"
}

case "${1:-release}" in
  test) in_container swift test --scratch-path /build ;;
  release)
    in_container swift build -c release --product joystick-ai --static-swift-stdlib -Xlinker -s --scratch-path /build
    [[ -z ${2:-} ]] || install -m 755 "$CACHE/release/joystick-ai" "$2"
    ;;
  *) echo "usage: app/build.sh test | release [output-file]" >&2; exit 2 ;;
esac
