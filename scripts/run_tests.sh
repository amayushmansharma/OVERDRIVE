#!/bin/zsh
set -euo pipefail
CONFIG="${1:-debug}"
CLT_FW="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
CLT_LIB="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"

swift test -c "$CONFIG" \
  -Xswiftc "-F${CLT_FW}" \
  -Xlinker "-F${CLT_FW}" \
  -Xlinker -rpath -Xlinker "${CLT_FW}" \
  -Xlinker -rpath -Xlinker "${CLT_LIB}"
