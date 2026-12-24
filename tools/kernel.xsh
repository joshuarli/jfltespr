##! Fetches the locked Linux release and builds the ARMv7 kernel for QEMU's `virt` board.

use host

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let work = fp"{cache}/kernel"
let name = f"linux-{lock.kernel.version}"

proc build() {
  host.unpacked(lock.kernel.url, lock.kernel.sha256, fp"{work}/{name}")
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: work, path: "/work", writable: true), host.Bind(source: root, path: "/repo", writable: false)],
    environment: {
      PATH: "/usr/bin:/bin:/usr/sbin:/sbin",
      HOME: "/tmp",
      LANG: "C.UTF-8",
      ARCH: "arm",
      CROSS_COMPILE: "arm-linux-gnueabihf-",
      KBUILD_OUTPUT: "/work/out-virt",
      KBUILD_BUILD_TIMESTAMP: lock.kernel.build_timestamp,
      KBUILD_BUILD_USER: "jfltespr",
      KBUILD_BUILD_HOST: "builder",
    },
    cwd: f"/work/{name}",
    network: false,
  )
  let patches = [f"/repo/patches/kernel/{entry.name}" for entry in fs.children(fp"{root}/patches/kernel")? |> sort-by .name]
  let command = ["/bin/sh", "/repo/tools/kernel/build.sh", "/repo/kernel/virt-armv7.config", @patches]
  host.logged(
    host.budgeted(host.admits(), "jf-kernel", "3G", "90m", host.container_argv(box, command)),
    fp"{cache}/logs/kernel-virt.log",
  )
  let image = fp"{work}/out-virt/arch/arm/boot/zImage"
  print f"{image} {hash.sha256(image)?.hex()}"
}

build()
