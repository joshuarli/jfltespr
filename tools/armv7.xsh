##! Boots the locked ARMv7 kernel under QEMU emulation with an initramfs that ends by printing `probe-result`.
##
## The outer half enters the VM image inside a budgeted leaf; the inner half, `tools/vm/boot.xsh`, supervises QEMU there.

use host

let root = host.repository()?
let cache = host.cache()?

cli main(initramfs: Path, memory = 1024, seconds = 120) {
  let runtime = p"/proc/self/exe".readlink()?
  let library = fp"{e"XSH_MODULE_PATH"?}"
  let place = fp"{cache}/vm"
  place.mkdir()
  let kernel = fp"{cache}/kernel/out-virt/arch/arm/boot/zImage"
  let initrd = path.absolute(initramfs)?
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
