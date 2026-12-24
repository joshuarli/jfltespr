##! Packs the built ARMv7 phone and boots it headless under QEMU emulation, with its checks and adb inside a container that has no network.

use host

let root = host.repository()?
let cache = host.cache()?
let place = fp"{cache}/virt-arm"

proc pack() {
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [
      host.Bind(source: cache, path: "/work", writable: true),
      host.Bind(source: fp"{cache}/tmp", path: "/tmp", writable: true),
      host.Bind(source: place, path: "/run", writable: true),
      host.Bind(source: root, path: "/srv", writable: false),
    ],
    environment: {PATH: "/usr/sbin:/usr/bin:/sbin:/bin", HOME: "/tmp", LANG: "C.UTF-8"},
    cwd: "/run",
    network: false,
  )
  let command = [
    "/bin/sh",
    "/srv/tools/vm/assemble_virt_arm.sh",
    "/work/grapheneos",
    "/work/out/virtual-armv7",
    "/work/kernel/out-virt",
    "/run/image",
  ]
  host.logged(host.container_argv(box, command), fp"{cache}/logs/virt-arm-image.log")
}

## Boots with MEMORY MiB and CORES vCPUs, `boots` times in all, the first from an empty data partition.
cli main(memory = 2048, cores = 4, boots = 2, seconds = 1800) {
  let runtime = p"/proc/self/exe".readlink()?
  let library = fp"{e"XSH_MODULE_PATH"?}"
  fp"{place}/home".mkdir()
  pack()
  let box = host.Container(
    rootfs: fp"{cache}/vmfs",
    binds: [
      host.Bind(source: cache, path: "/work", writable: true),
      host.Bind(source: place, path: "/run", writable: true),
      host.Bind(source: root, path: "/srv", writable: false),
      host.Bind(source: runtime.parent(), path: "/opt", writable: false),
      host.Bind(source: library, path: "/mnt", writable: false),
    ],
    environment: {PATH: "/usr/bin:/bin", HOME: "/run/home", XSH_MODULE_PATH: "/mnt"},
    cwd: "/run",
    network: false,
  )
  let command = [
    f"/opt/{runtime.name()}",
    "/srv/tools/vm/virt_arm.xsh",
    "--",
    f"{memory}",
    f"{cores}",
    f"{boots}",
    f"{seconds}",
  ]
  let log = fp"{cache}/logs/virt-arm.log"
  host.logged(host.budgeted(host.admits(), "jf-virt-arm", f"{memory + 2048}M", "60m", host.container_argv(box, command)), log)
  print log.read_text()?.trim()
}
