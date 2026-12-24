#!/bin/sh
# Checks an APK's signatures and alignment, then records the signer. Usage: verify.sh JAVA APKSIGNER_JAR ZIPALIGN MIN_SDK APK OUT
set -eu
java=$1
apksigner=$2
zipalign=$3
min_sdk=$4
apk=$5
out=$6
"$zipalign" -c -P 16 4 "$apk"
"$java" -jar "$apksigner" verify --min-sdk-version "$min_sdk" --print-certs "$apk" > "$out"
