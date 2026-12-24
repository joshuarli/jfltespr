#!/bin/sh
# Runs every check that needs neither the Android tree nor a container. Usage: tools/check.sh
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$here"
mkdir -p .work/tmp
products=$(sh bootstrap/xsh-products .work/tmp/xsh-products.json)
eval "$products"
"$XSHT" check tools tests/host
"$XSHT" test
shellcheck --shell=sh --enable=check-extra-masked-returns tools/check.sh tools/apk/*.sh tools/kernel/*.sh tools/native/*.sh tools/vm/*.sh
