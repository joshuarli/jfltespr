#!/bin/sh
# Splits a signed metadata file of GrapheneOS's app repository, and fails unless the signify key KEY signed it.
# Usage: verify.sh SIGNED KEY JSON. The signed text is the first line without its end; the last line is the signature.
set -eu
work=$(mktemp -d "${TMPDIR:-/tmp}/verify.XXXXXX")
trap 'rm -r "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
head -n 1 "$1" | tr -d '\n' > "$work/json"
tail -n 1 "$1" | base64 -d | tail -c 64 > "$work/signature"
# An Ed25519 public key in DER is these twelve bytes and the key, which a signify key holds after its algorithm and number.
{ printf '\060\052\060\005\006\003\053\145\160\003\041\000'; printf %s "$2" | base64 -d | tail -c 32; } > "$work/key"
openssl pkeyutl -verify -pubin -keyform DER -inkey "$work/key" -rawin -in "$work/json" -sigfile "$work/signature"
cp "$work/json" "$3"
