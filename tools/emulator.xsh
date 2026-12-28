##! Packs the built emulator product and boots it headless under KVM, with its checks and adb inside a container that has no network.

use host

let root = host.repository()?
let cache = host.cache()?

## Boots with MEMORY MiB and CORES vCPUs, `boots` times in all, the first from an empty data partition.
cli main(memory = 2048, cores = 4, boots = 3, seconds = 300) {
  let runtime = p"/proc/self/exe".readlink()?
  let library = fp"{e"XSH_MODULE_PATH"?}"
  let place = fp"{cache}/emulator"
  let tree = "/work/grapheneos"
  let out = "/work/out/virtual-x86_64"
  let prebuilt = f"{tree}/prebuilts/android-emulator/linux-x86_64"
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [
      host.Bind(source: cache, path: "/work", writable: true),
      host.Bind(source: fp"{cache}/tmp", path: "/tmp", writable: true),
      host.Bind(source: place, path: "/run", writable: true),
      host.Bind(source: root, path: "/srv", writable: false),
      host.Bind(source: runtime.parent(), path: "/opt", writable: false),
      host.Bind(source: library, path: "/mnt", writable: false),
    ],
    environment: {
      PATH: f"{prebuilt}:{out}/host/linux-x86/bin:/usr/sbin:/usr/bin:/sbin:/bin",
      HOME: "/run/home",
      LANG: "C.UTF-8",
      LD_LIBRARY_PATH: f"{prebuilt}/lib64:{prebuilt}/lib64/qt/lib",
      JFLTESPR_CACHE: "/work",
      XSH_MODULE_PATH: "/mnt",
      ANDROID_BUILD_TOP: tree,
      ANDROID_PRODUCT_OUT: "/run/image",
    },
    cwd: "/run",
    network: false,
  )
  fp"{place}/home".mkdir()
  let log = fp"{cache}/logs/emulator-{memory}.log"
  host.logged(
    host.container_argv(box, ["/bin/sh", "/srv/tools/vm/assemble_emulator.sh", tree, out, "/run/image"]),
    fp"{cache}/logs/emulator-image.log",
  )
  let inner = [
    f"/opt/{runtime.name()}",
    "/srv/tools/vm/emulator.xsh",
    "--",
    f"{memory}",
    f"{cores}",
    f"{boots}",
    f"{seconds}",
  ]
  let contained = host.container_argv(box, inner)
  let argv = [contained[0], "--cap-add", "CAP_NET_ADMIN", @contained |> drop(1)]
  host.logged(host.budgeted(host.admits(), "jf-emulator", f"{memory + 4096}M", "60m", argv), log)
  print log.read_text()?.trim()
}
