#!/bin/sh
# Compiles Java sources against an Android platform and packs the classes with fixed metadata.
# HIDE_JAVA is AOSP's android.annotation.Hide: AIDL's generated code names it, but the public SDK jar lacks it, so it is compiled
# for the class path only and never packed.
# Usage: javac_jar.sh JAVA_HOME PLATFORM_JAR HIDE_JAVA OUT_JAR SOONG_ZIP SOURCE...
set -eu
javac=$1/bin/javac
platform=$2
hide_java=$3
out=$4
soong_zip=$5
shift 5
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$scratch/compile-only" "$scratch/classes"
"$javac" -encoding UTF-8 -nowarn -Xlint:-options -source 8 -target 8 -bootclasspath "$platform" -d "$scratch/compile-only" "$hide_java"
"$javac" -encoding UTF-8 -g -Xlint:all,-options,-serial -Werror -source 8 -target 8 -bootclasspath "$platform" \
    -classpath "$scratch/compile-only" -d "$scratch/classes" "$@"
"$soong_zip" -jar -o "$out" -C "$scratch/classes" -D "$scratch/classes"
