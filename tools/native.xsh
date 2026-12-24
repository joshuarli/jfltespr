##! Compiles D8 and Turbine from the locked tree ahead of time into `prebuilts/jfltespr`, where `patches/build` makes Soong run them.

use host

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let tree = fp"{cache}/grapheneos"
let script = fp"{root}/tools/native/build.sh"
let out = fp"{tree}/prebuilts/jfltespr"
let stamp = fp"{out}/inputs.json"

proc inputs() -> Result[Str, Error] {
  let jars = [fp"{tree}/prebuilts/r8/r8.jar", fp"{tree}/prebuilts/build-tools/common/framework/turbine.jar", script]
  json.encode([lock.graalvm.sha256, lock.android.commit, @[hash.sha256(path)?.hex() for path in jars]])?
}

proc build() {
  let wanted = inputs()?
  if stamp.exists() and stamp.read_text()? == wanted {
    print "native tools are current"
    return
  }

  host.unpacked(lock.graalvm.url, lock.graalvm.sha256, fp"{cache}/graalvm")
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: cache, path: "/work", writable: true), host.Bind(source: root, path: "/repo", writable: false)],
    environment: {PATH: "/usr/bin:/bin", HOME: "/tmp", LANG: "C.UTF-8", TMPDIR: "/work/tmp"},
    cwd: "/work",
    network: false,
  )
  let command = [
    "/bin/sh",
    "/repo/tools/native/build.sh",
    "/work/grapheneos",
    "/work/graalvm",
    "/work/grapheneos/prebuilts/jfltespr",
  ]
  host.logged(
    host.budgeted(host.admits(), "jf-native", "8G", "90m", host.container_argv(box, command)),
    fp"{cache}/logs/native.log",
  )
  stamp.write_atomic(wanted)
  print "built native d8 and turbine"
}

build()
