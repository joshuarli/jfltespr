##! Packs a built Arm phone, virtual or real, and boots it headless under QEMU, with its checks and adb inside a container that has no network. With `--play` it instead runs a phone for a person: on the internet, with Google Play installed.

use host
use layout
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
  let common = [
    "/work/grapheneos",
    f"/work/out/{target.output}",
    target.device,
    f"/work/kernel/out-{kernel.board}",
    f"{registry.boot_directory(kernel, fp"/work/kernel/out-{kernel.board}")}/{kernel.image}",
  ]
  let rules = layout.layout(target.name)
  let command = if rules == null { ["/srv/tools/vm/assemble_virt_arm.sh", @common, "/run/image"] } else {
    [
      "/srv/tools/vm/assemble_phone.sh",
      @common,
      if rules.panels.is_empty() { f"/work/out/{target.output}/target/product/{target.device}/boot.img" } else { f"/work/phone/{target.name}/boot-{rules.panels[0]}.img" },
      rules.misc,
      "/run/image",
      @[f"{partition}={image}" for {key: partition, value: image} in rules.images],
    ]
  }
  host.logged(host.container_argv(box, ["/bin/sh", @command]), fp"{cache}/logs/{target.name}-image.log")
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
      JFLTESPR_CACHE: "/work",
      XSH_MODULE_PATH: "/mnt",
      # The guest reaches every TCP port of the container's loopback through QEMU, and adb's server obeys anyone who connects.
      ADB_SERVER_SOCKET: "localfilesystem:/run/adb",
    },
    cwd: "/run",
    network:,
  )
}

proc inner(script: Str, arguments: List[Str]) -> Result[List[Str], Error] {
  [f"/opt/{p"/proc/self/exe".readlink()?.name()}", f"/srv/tools/vm/{script}.xsh", "--", @arguments]
}

# The phone's data partition holds the person's account once they sign in, so its directory is closed to other users and only a fresh start replaces it.
proc serve(target: registry.Target, kernel: registry.Kernel, memory: Int, cores: Int, fresh: Bool) {
  let play = if target.name == "virtual-armv7" { fp"{cache}/play" } else { fp"{cache}/play-{target.arch}" }
  # The ARMv7 phone came first and keeps its directory, which may hold a signed-in account.
  let place = fp"{play}/{if target.name == "virtual-armv7" { "phone" } else { target.name }}"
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
    @inner("session", [f"{target.arch}", f"{memory}", f"{cores}", f"{target.screen.width}", f"{target.screen.height}"])?,
  ]
  let log = fp"{cache}/logs/{target.name}-play.log"
  print f"The phone's screen is a VNC server on {place}/vnc.sock; from another machine: ssh -L 5900:{place}/vnc.sock THIS-HOST, then open localhost:5900."
  print f"Progress is in {log}. Powering the phone off ends the session."
  let argv = host.container_argv(guest_box(place, true, binds)?, command)
  host.logged(host.budgeted(host.admits(), "jf-play", f"{memory + 2048}M", "60m", argv), log)
}

## Runs the checks on this Mac, under its hypervisor, with an image packed on the Linux build host.
proc on_mac(target: registry.Target, place: Path, arguments: List[Str]) {
  guard fp"{place}/image/bootconfig".exists()? and fp"{cache}/out/apk".exists()? else {
    fail f"a Mac cannot pack the phone; copy {place.name()}/image and out/apk from the build host's cache to {cache}"
  }
  let archive = host.lock(root)?.platform_tools_mac
  let tools = fp"{cache}/platform-tools-{archive.sha256[..12]}"
  host.unpacked(archive.url, archive.sha256, tools)
  fp"{place}/home".mkdir()
  run cp -c fp"{place}/image/empty-data.img" fp"{place}/image/data.img"
  let environment: Map[Str] = {
    PATH: f"{tools}:{e"PATH"?}",
    JFLTESPR_CACHE: cache.display(),
    HOME: f"{place}/home",
    ADB_SERVER_SOCKET: f"localfilesystem:{place}/adb",
  }
  let settings = [f"{key}={value}" for {key, value} in environment]
  let checks = ["sh", f"{root}/bootstrap/buildlib-tasks", f"{root}/tools/vm/virt_arm.xsh", @arguments]
  let log = fp"{cache}/logs/{target.name}-boot.log"
  host.logged(["env", "-C", place.display(), @settings, @checks], log)
  print log.read_text()?.trim()
}

## TARGET is a virtual Arm phone, or a real phone, whose own images then run on the virtual phone's kernel and hardware. That says nothing about the phone's kernel, drivers or bootloader. Boots with MEMORY MiB, where 0 is what the phone has, and CORES vCPUs, `boots` times in all, the first from an empty data partition. With `--play` it boots once and keeps that phone's data for the next session unless `--fresh` is given. With `--pack-only` it only packs, for a Mac to boot.
cli main(target = "virtual-armv7", memory = 0, cores = 4, boots = 2, seconds = 180, play = false, fresh = false, pack_only = false) {
  guard let phone = registry.find(target) else { fail f"unknown target {target}; one of {registry.names()}" }
  guard let kernel = registry.virtual_kernel(phone) else { fail f"{target} does not run under QEMU here" }
  let real = phone.packaging == .BootImage
  let memory = if memory == 0 { phone.memory } else { memory }
  let place = if real { fp"{cache}/{target}-rehearsal" } else { fp"{cache}/{target}-phone" }
  if play {
    guard ! real else { fail f"{target} has no network under QEMU" }
    serve(phone, kernel, memory, cores, fresh)
    return
  }

  let arguments = [
    f"{phone.arch}",
    f"{memory}",
    f"{cores}",
    f"{boots}",
    f"{seconds}",
    phone.device,
    if real { "real" } else { "virtual" },
    f"{phone.screen.width}",
    f"{phone.screen.height}",
  ]
  if (run.text uname -s).trim() == "Darwin" {
    on_mac(phone, place, arguments)
    return
  }

  fp"{place}/home".mkdir()
  pack(phone, kernel, place)
  return when pack_only
  let command = inner("virt_arm", arguments)?
  let log = fp"{cache}/logs/{target}-boot.log"
  let argv = host.container_argv(guest_box(place, false, [])?, command)
  host.logged(host.budgeted(host.admits(), "jf-virt-arm", f"{memory + 2048}M", "60m", argv), log)
  print log.read_text()?.trim()
}
