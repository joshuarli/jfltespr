##! Boots the locked ARMv7 kernel under QEMU emulation with an initramfs that prints `probe-result` and powers off.
##
## The outer half enters the VM image inside a budgeted leaf; the inner half, `tools/vm/boot.xsh`, supervises QEMU there.

use host

let root = host.repository()?
let cache = host.cache()?

## Builds the kernel and ABI probe, whose guest runs without any Android userspace.
proc build_probe() -> Result[Path, Error] {
  let place = fp"{cache}/vm"
  place.mkdir()
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: root, path: "/repo"), host.Bind(source: place, path: "/work")],
    environment: {PATH: "/usr/bin:/bin", TMPDIR: "/tmp"},
    cwd: "/work",
    network: false,
  )
  let command = ["/bin/sh", "/repo/tools/vm/build_probe.sh", "/repo/tests/armv7/probe_init.c", "/work/probe.cpio.gz"]
  host.logged(host.container_argv(box, command), fp"{cache}/logs/armv7-probe.log")
  fp"{place}/probe.cpio.gz"
}

## Boots INITRAMFS, or with none given, builds and boots `tests/armv7/probe_init.c`.
cli main(memory = 1024, seconds = 120, ...initramfs: List[Path]) {
  let runtime = p"/proc/self/exe".readlink()?
  let library = fp"{e"XSH_MODULE_PATH"?}"
  let place = fp"{cache}/vm"
  place.mkdir()
  let kernel = fp"{cache}/kernel/out-virt/arch/arm/boot/zImage"
  let initrd = path.absolute(if initramfs.is_empty() { build_probe()? } else { initramfs[0] })?
  let box = host.Container(
    rootfs: fp"{cache}/vmfs",
    binds: [
      host.Bind(source: place, path: "/run"),
      host.Bind(source: root, path: "/srv"),
      host.Bind(source: runtime.parent(), path: "/opt"),
      host.Bind(source: library, path: "/mnt"),
      host.Bind(source: kernel.parent(), path: "/media"),
      host.Bind(source: initrd.parent(), path: "/home"),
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
