#!/bin/sh
# Usage: build.sh TREE GRAALVM OUT
# Compiles the tree's own D8, with Soong's wrapper, and Turbine ahead of time. A traced run on a small input records the reflection each jar uses,
# so the recorded names always match the jar.
set -eu
tree=$1
graal=$2
out=$3
platform=$tree/prebuilts/sdk/37.2/public/android.jar
r8=$tree/prebuilts/r8/r8.jar
turbine=$tree/prebuilts/build-tools/common/framework/turbine.jar
dexer=com.android.tools.r8wrappers.D8Wrapper
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

compile() {
    name=$1
    shift
    "$graal/bin/native-image" -J-Xmx6g --parallelism=8 --no-fallback --gc=serial -march=x86-64-v3 \
        "-H:ConfigurationFileDirectories=$work/$name" -o "$work/$name.bin" "$@"
}

traced() {
    name=$1
    shift
    "$graal/bin/java" "-agentlib:native-image-agent=config-output-dir=$work/$name" "$@"
}

mkdir -p "$out" "$work/classes" "$work/wrapper"
printf 'package sample;\npublic class Sample { public Runnable run() { return () -> System.out.println("x"); } }\n' > "$work/Sample.java"
"$graal/bin/javac" --release 17 -d "$work/classes" "$work/Sample.java"
"$graal/bin/jar" --create --file "$work/sample.jar" -C "$work/classes" .

find "$tree/prebuilts/r8/src" -name '*.java' > "$work/wrapper.sources"
"$graal/bin/javac" -nowarn -cp "$r8" -d "$work/wrapper" "@$work/wrapper.sources"

traced d8 -cp "$r8:$work/wrapper" "$dexer" --release --min-api 26 --lib "$platform" --output "$work/dex.zip" --no-dex-input-jar "$work/sample.jar"
traced turbine -jar "$turbine" --output "$work/header.jar" --sources "$work/Sample.java" --bootclasspath "$platform"
compile d8 -cp "$r8:$work/wrapper" "$dexer"
compile turbine -jar "$turbine"

for name in d8 turbine; do
    mv "$work/$name.bin" "$out/$name.new"
    mv "$out/$name.new" "$out/$name"
done
