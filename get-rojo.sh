#!/usr/bin/env bash
# Downloads the pinned Rojo release into tools/.
# Rojo 7.7.1 is what this project was built and verified with.
set -euo pipefail

VERSION="7.7.1"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
URL="https://github.com/rojo-rbx/rojo/releases/download/v${VERSION}/rojo-${VERSION}-linux-x86_64.zip"

echo "Downloading Rojo ${VERSION} from ${URL}"
curl -fsSL "${URL}" -o "${DIR}/rojo.zip"
unzip -o -q "${DIR}/rojo.zip" -d "${DIR}"
chmod +x "${DIR}/rojo"
"${DIR}/rojo" --version
echo "Rojo ready at tools/rojo"
