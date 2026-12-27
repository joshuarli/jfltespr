##! Boots a virtual phone's kernel under QEMU emulation with an initramfs that prints `probe-result` or `report-result` and powers off.
##
## The outer half enters the VM image inside a budgeted leaf; the inner half, `tools/vm/boot.xsh`, supervises QEMU there.

use host
use registry

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?

enum Probe: Str { Kernel = "kernel", Report = "report", Bpf = "bpf", Userspace = "userspace" }

## Builds the initramfs of one probe.
proc build_probe(arch: registry.Arch, probe: Probe) -> Result[Path, Error] {
  let place = fp"{cache}/vm"
  place.mkdir()
  let tree = "/work/grapheneos"
  guard let phone = registry.find("virtual-armv7") else { fail "the registry has no ARMv7 virtual phone" }
  let command = match probe {
    Kernel => ["/repo/tools/vm/build_probe.sh", f"{arch}", "/repo/tests/kernel/probe_init.c"]
    Report => ["/repo/tools/vm/build_probe.sh", f"{arch}", "/repo/tools/phone/report_init.c"]
    Bpf => [
      "/repo/tools/vm/build_bpf_probe.sh",
      tree,
      f"{tree}/prebuilts/clang/host/linux-x86/{lock.android.clang}/bin",
      "/repo/tests/armv7/bpf_load.c",
    ]
    Userspace => [
      "/repo/tools/vm/build_userspace.sh",
      f"/work/out/{phone.output}/target/product/{phone.device}",
      "/repo/tests/armv7/mount_init.c",
      "/repo/tests/armv7/userspace_probe.sh",
    ]
  }
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: root, path: "/repo", writable: false), host.Bind(source: cache, path: "/work", writable: true)],
    environment: {PATH: "/usr/bin:/bin", TMPDIR: "/tmp"},
    cwd: "/work",
    network: false,
  )
  host.logged(
    host.container_argv(box, ["/bin/sh", @command, f"/work/vm/{arch}-{probe}.cpio.gz"]),
    fp"{cache}/logs/{arch}-probe-{probe}.log",
  )
  fp"{place}/{arch}-{probe}.cpio.gz"
}

## Boots INITRAMFS on the kernel BOARD, or with none given, builds and boots a probe: the kernel, the phones' diagnostic report, Android's network BPF programs, or Android's linker, C library and shell. The last two exist for ARMv7 only.
cli main(board = "virt", probe = "kernel", memory = 1024, seconds = 180, ...initramfs: List[Path]) {
  guard let chosen = probe.require(Probe) else {
    eprint f"unknown probe {probe}; one of kernel, report, bpf, userspace"
    exit 2
  }
  guard let entry = registry.kernel(board) else { fail f"unknown board {board}" }
  guard entry.arch == .Arm or chosen == .Kernel or chosen == .Report else { fail f"the {probe} probe exists for ARMv7 only" }

  let runtime = p"/proc/self/exe".readlink()?
  let library = fp"{e"XSH_MODULE_PATH"?}"
  let place = fp"{cache}/vm"
  place.mkdir()
  let kernel = registry.boot_directory(entry, fp"{cache}/kernel/out-{board}") / entry.image
  let initrd = path.absolute(if initramfs.is_empty() { build_probe(entry.arch, chosen)? } else { initramfs[0] })?
  let box = host.Container(
    rootfs: fp"{cache}/vmfs",
    binds: [
      host.Bind(source: place, path: "/run", writable: true),
      host.Bind(source: root, path: "/srv", writable: false),
      host.Bind(source: runtime.parent(), path: "/opt", writable: false),
      host.Bind(source: library, path: "/mnt", writable: false),
      host.Bind(source: kernel.parent(), path: "/media", writable: false),
      host.Bind(source: initrd.parent(), path: "/home", writable: false),
    ],
    environment: {PATH: "/usr/bin:/bin", HOME: "/tmp", XSH_MODULE_PATH: "/mnt"},
    cwd: "/run",
    network: false,
  )
  let command = [
    f"/opt/{runtime.name()}",
    "/srv/tools/vm/boot.xsh",
    "--",
    f"{entry.arch}",
    f"/media/{kernel.name()}",
    f"/home/{initrd.name()}",
    f"{memory}",
    f"{seconds}",
    if chosen == .Report { "report-result done" } else { "probe-result PASS" },
  ]
  let log = fp"{cache}/logs/{board}-vm.log"
  host.logged(
    host.budgeted(host.admits(), "jf-vm", f"{memory + 512}M", "30m", host.container_argv(box, command)),
    log,
  )
  print log.read_text()?.trim()
}
