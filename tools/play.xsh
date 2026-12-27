##! Downloads Google's ARM64 Play packages, unmodified, from GrapheneOS's app repository for the ARM64 phone's `--play` session. They stay in the cache, because nobody but Google may redistribute them from here.

use host

type Variant = {versionCode: Int, versionName: Str, channel: Str, abis: List[Str]?, maxSdk: Int?, apks: List[Str], apkHashes: List[Str]}

type Package = {variants: Map[Variant]}

type Metadata = {packages: Map[Package]}

let root = host.repository()?
let apps = host.lock(root)?.apps
let cache = host.cache()?
let place = fp"{cache}/play-arm64"

proc metadata() -> Result[Metadata, Error] {
  place.mkdir()
  let signed = fp"{place}/metadata.sjson"
  run curl --fail --silent --show-error --proto =https --output $signed f"{apps.url}/metadata.1.0.sjson"
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: root, path: "/repo", writable: false), host.Bind(source: place, path: "/work", writable: true)],
    environment: {PATH: "/usr/bin:/bin", TMPDIR: "/tmp"},
    cwd: "/work",
    network: false,
  )
  host.logged(
    host.container_argv(box, ["/bin/sh", "/repo/tools/play/verify.sh", "metadata.sjson", apps.key, "metadata.json"]),
    fp"{cache}/logs/play-metadata.log",
  )
  json.read(fp"{place}/metadata.json")?.require(Metadata)?
}

## Whether an English ARM64 phone needs the split NAME. Languages have two or three letters.
pure wanted(name: Str) -> Bool {
  guard ".config." in name or name.starts_with("split_config.") else { return true }
  let config = name.split("config.")[1].split(".")[0]
  config in ["arm64_v8a", "en", "xhdpi", "xxhdpi"]
}

proc fetch(name: Str, directory: Str, variants: List[Variant]) {
  let usable = [
    variant for variant in variants
    if variant.channel == "stable" and variant.maxSdk == null and "arm64-v8a" in (variant.abis ?? ["arm64-v8a"])
  ] |> sort-by .versionCode
  guard ! usable.is_empty() else { fail f"the repository has no current ARM64 {name}" }
  let newest = usable[-1]
  for index in range(0, newest.apks.len()) {
    let file = newest.apks[index]
    continue when ! wanted(file)
    let url = f"{apps.url}/packages/{name}/{newest.versionCode}/{file}"
    host.downloaded(url, newest.apkHashes[index], fp"{place}/mirror/{directory}-{newest.versionCode}/{file}")
  }

  print f"{name} {newest.versionName}"
}

let found = metadata()?
for {name, directory} in [{name: "com.google.android.gms", directory: "gms"}, {name: "com.android.vending", directory: "vending"}] {
  fetch(name, directory, [variant for {value: variant} in found.packages[name].variants])
}
