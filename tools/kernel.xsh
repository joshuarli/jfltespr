##! Fetches the locked kernel source and builds the ARMv7 kernel of one board: QEMU's `virt` machine, or the phone.

use host

enum Board: Str { Virt = "virt", Phone = "jfltespr" }

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let work = fp"{cache}/kernel"

cli main(board = "virt") {
  guard let chosen = board.require(Board) else {
    eprint f"unknown board {board}; one of virt, jfltespr"
    exit 2
  }

  host.checked_out(lock.kernel.url, lock.kernel.commit, fp"{work}/linux")
  let samsung = lock.donors["lineage-kernel-jf"]
  host.checked_out(samsung.url, samsung.commit, fp"{work}/samsung")
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: work, path: "/work", writable: true), host.Bind(source: root, path: "/repo", writable: false)],
    environment: {
      PATH: "/usr/bin:/bin:/usr/sbin:/sbin",
      HOME: "/tmp",
      LANG: "C.UTF-8",
      ARCH: "arm",
      CROSS_COMPILE: "arm-linux-gnueabihf-",
      KBUILD_OUTPUT: f"/work/out-{chosen}",
      KBUILD_BUILD_TIMESTAMP: lock.kernel.build_timestamp,
      KBUILD_BUILD_VERSION: "1",
      KBUILD_BUILD_USER: "jfltespr",
      KBUILD_BUILD_HOST: "builder",
    },
    cwd: "/work/linux",
    network: false,
  )
  let command = ["/bin/sh", "/repo/tools/kernel/build.sh", f"{chosen}", "/repo", "/work/samsung"]
  host.logged(
    host.budgeted(host.admits(), "jf-kernel", "4G", "90m", host.container_argv(box, command)),
    fp"{cache}/logs/kernel-{chosen}.log",
  )
  let image = fp"{work}/out-{chosen}/arch/arm/boot/zImage"
  print f"{image} {hash.sha256(image)?.hex()}"
}
