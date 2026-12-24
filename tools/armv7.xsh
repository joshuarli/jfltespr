##! Boots the locked ARMv7 kernel under QEMU emulation with an initramfs that prints `probe-result` and powers off.
##
## The outer half enters the VM image inside a budgeted leaf; the inner half, `tools/vm/boot.xsh`, supervises QEMU there.

use host

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?

enum Probe: Str { Kernel = "kernel", Bpf = "bpf", Userspace = "userspace" }

## Builds the initramfs of one probe.
proc build_probe(probe: Probe) -> Result[Path, Error] {
  let place = fp"{cache}/vm"
  place.mkdir()
  let tree = "/work/grapheneos"
  let command = match probe {
    Kernel => ["/repo/tools/vm/build_probe.sh", "/repo/tests/armv7/probe_init.c"]
    Bpf => [
      "/repo/tools/vm/build_bpf_probe.sh",
      tree,
      f"{tree}/prebuilts/clang/host/linux-x86/{lock.android.clang}/bin",
      "/repo/tests/armv7/bpf_load.c",
    ]
    Userspace => [
      "/repo/tools/vm/build_userspace.sh",
      "/work/out/virtual-armv7/target/product/virt_arm",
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
    host.container_argv(box, ["/bin/sh", @command, f"/work/vm/{probe}.cpio.gz"]),
    fp"{cache}/logs/armv7-probe-{probe}.log",
  )
  fp"{place}/{probe}.cpio.gz"
}

## Boots INITRAMFS, or with none given, builds and boots a probe: the kernel, Android's network BPF programs, or Android's linker, C library and shell.
cli main(probe = "kernel", memory = 1024, seconds = 180, ...initramfs: List[Path]) {
  guard let chosen = probe.require(Probe) else {
    eprint f"unknown probe {probe}; one of kernel, bpf, userspace"
    exit 2
  }

  let runtime = p"/proc/self/exe".readlink()?
  let library = fp"{e"XSH_MODULE_PATH"?}"
  let place = fp"{cache}/vm"
  place.mkdir()
  let kernel = fp"{cache}/kernel/out-virt/arch/arm/boot/zImage"
  let initrd = path.absolute(if initramfs.is_empty() { build_probe(chosen)? } else { initramfs[0] })?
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
    f"/media/{kernel.name()}",
    f"/home/{initrd.name()}",
    f"{memory}",
    f"{seconds}",
  ]
  let log = fp"{cache}/logs/armv7-vm.log"
  host.logged(
    host.budgeted(host.admits(), "jf-vm", f"{memory + 512}M", "30m", host.container_argv(box, command)),
    log,
  )
  print log.read_text()?.trim()
}
