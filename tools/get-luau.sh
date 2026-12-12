#!/usr/bin/env bash
# Downloads the pinned Luau command line tools into tools/luau/.
# Luau 0.750 is what this project is compiled and checked with.
set -euo pipefail

VERSION="0.750"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
URL="https://github.com/luau-lang/luau/releases/download/${VERSION}/luau-ubuntu.zip"

echo "Downloading Luau ${VERSION} from ${URL}"
mkdir -p "${DIR}/luau"
curl -fsSL "${URL}" -o "${DIR}/luau.zip"
unzip -o -q "${DIR}/luau.zip" -d "${DIR}/luau"
chmod +x "${DIR}/luau/luau" "${DIR}/luau/luau-compile" "${DIR}/luau/luau-analyze"
echo "Luau ready at tools/luau"
