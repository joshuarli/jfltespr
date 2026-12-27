##! Packs a built Arm virtual phone and boots it headless under QEMU emulation, with its checks and adb inside a container that has no network. With `--play` it instead runs a phone for a person: on the internet, with Google Play installed.

use host
use registry

let root = host.repository()?
let cache = host.cache()?

proc pack(target: registry.Target, kernel: registry.Kernel, place: Path) {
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
    f"/work/out/{target.name}",
    target.device,
    f"/work/kernel/out-{kernel.board}",
    f"{registry.boot_directory(kernel, fp"/work/kernel/out-{kernel.board}")}/{kernel.image}",
    "/run/image",
  ]
  host.logged(host.container_argv(box, command), fp"{cache}/logs/{target.name}-image.log")
}

## The container that runs QEMU on PLACE's image, with BINDS besides.
proc guest_box(place: Path, network: Bool, binds: List[host.Bind]) -> Result[host.Container, Error] {
  let runtime = p"/proc/self/exe".readlink()?
  let library = fp"{e"XSH_MODULE_PATH"?}"
  host.Container(
    rootfs: fp"{cache}/vmfs",
    binds: [
      host.Bind(source: cache, path: "/work", writable: true),
      host.Bind(source: place, path: "/run", writable: true),
      host.Bind(source: root, path: "/srv", writable: false),
      host.Bind(source: runtime.parent(), path: "/opt", writable: false),
      host.Bind(source: library, path: "/mnt", writable: false),
      @binds,
    ],
    environment: {
      PATH: "/usr/sbin:/usr/bin:/sbin:/bin",
      HOME: "/run/home",
      XSH_MODULE_PATH: "/mnt",
      # The guest reaches every TCP port of the container's loopback through QEMU, and adb's server obeys anyone who connects.
      ADB_SERVER_SOCKET: "localfilesystem:/run/adb",
    },
    cwd: "/run",
    network:,
  )
}

proc inner(script: Str, arch: registry.Arch, numbers: List[Int]) -> Result[List[Str], Error] {
  [f"/opt/{p"/proc/self/exe".readlink()?.name()}", f"/srv/tools/vm/{script}.xsh", "--", f"{arch}", @[f"{number}" for number in numbers]]
}

# The phone's data partition holds the person's account once they sign in, so its directory is closed to other users and only a fresh start replaces it.
proc serve(target: registry.Target, kernel: registry.Kernel, memory: Int, cores: Int, fresh: Bool) {
  let play = if target.name == "virtual-armv7" { fp"{cache}/play" } else { fp"{cache}/play-{target.arch}" }
  let place = fp"{play}/phone"
  fp"{place}/home".mkdir()
  run chmod 700 $place
  if fresh or ! fp"{place}/image/bootconfig".exists() { pack(target, kernel, place) }
  let binds = [
    host.Bind(source: root / "tools/vm/resolv.conf", path: "/etc/resolv.conf", writable: false),
    host.Bind(source: fp"{play}/mirror", path: "/play", writable: false),
  ]
  # pasta gives the container its own network, and internet_only.sh closes the way to every private one, this host's included.
  let command = [
    "pasta",
    "--config-net",
    "-4",
    "-a",
    "10.77.0.2",
    "-n",
    "30",
    "-g",
    "10.77.0.1",
    "--no-map-gw",
    "-t",
    "none",
    "-u",
    "none",
    "-T",
    "none",
    "-U",
    "none",
    "--",
    "sh",
    "/srv/tools/vm/internet_only.sh",
    @inner("session", target.arch, [memory, cores])?,
  ]
  let log = fp"{cache}/logs/{target.name}-play.log"
  print f"The phone's screen is a VNC server on {place}/vnc.sock; from another machine: ssh -L 5900:{place}/vnc.sock THIS-HOST, then open localhost:5900."
  print f"Progress is in {log}. Powering the phone off ends the session."
  let argv = host.container_argv(guest_box(place, true, binds)?, command)
  host.logged(host.budgeted(host.admits(), "jf-play", f"{memory + 2048}M", "60m", argv), log)
}

## TARGET is `virtual-armv7` or `virtual-arm64`. Boots with MEMORY MiB and CORES vCPUs, `boots` times in all, the first from an empty data partition. With `--play` it boots once and keeps that phone's data for the next session unless `--fresh` is given.
cli main(target = "virtual-armv7", memory = 2048, cores = 4, boots = 2, seconds = 180, play = false, fresh = false) {
  guard let phone = registry.find(target) else { fail f"unknown target {target}; one of {registry.names()}" }
  guard phone.packaging == .Qemu else { fail f"{target} does not run under QEMU" }
  guard let board = phone.kernel else { fail f"{target} has no kernel" }
  guard let kernel = registry.kernel(board) else { fail f"{target} names the unknown kernel {board}" }
  let place = fp"{cache}/{board}-phone"
  if play {
    serve(phone, kernel, memory, cores, fresh)
    return
  }

  fp"{place}/home".mkdir()
  pack(phone, kernel, place)
  let command = inner("virt_arm", phone.arch, [memory, cores, boots, seconds])?
  let log = fp"{cache}/logs/{target}-boot.log"
  let argv = host.container_argv(guest_box(place, false, [])?, command)
  host.logged(host.budgeted(host.admits(), "jf-virt-arm", f"{memory + 2048}M", "60m", argv), log)
  print log.read_text()?.trim()
}
