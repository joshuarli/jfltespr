#!/bin/sh
# Fails when the final kernel configuration lacks an option that was requested, or keeps one that was refused.
# Usage: check_config.sh REQUESTED CONFIG
set -eu
requested=$1
config=$2
lost=0
refuse() {
    if grep -q "^$1=" "$config"; then
        lost=1
        printf 'kept on: %s\n' "$1" >&2
    fi
}
while read -r line; do
    case $line in
        '# '*' is not set') option=${line#'# '}; refuse "${option%' is not set'}" ;;
        '' | '#'*) continue ;;
        *=n) refuse "${line%=n}" ;;
        *) if ! grep -qxF "$line" "$config"; then lost=1; printf 'dropped: %s\n' "$line" >&2; fi ;;
    esac
done < "$requested"
[ "$lost" -eq 0 ]
