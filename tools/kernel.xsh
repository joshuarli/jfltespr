##! Fetches the locked Linux release and builds the ARMv7 kernel for QEMU's `virt` board.

use host

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let work = fp"{cache}/kernel"
let name = f"linux-{lock.kernel.version}"

proc fetch() {
  let source = fp"{work}/{name}"
  return when source.exists()
  work.mkdir()
  let archive_path = fp"{work}/{name}.tar.xz"
  if ! archive_path.exists() { run curl --fail --location --proto =https --output $archive_path ${lock.kernel.url} }
  let digest = hash.sha256(archive_path)?.hex()
  guard digest == lock.kernel.sha256 else { fail f"{archive_path} has SHA-256 {digest}, not the locked one" }
  let partial = fp"{work}/{name}.partial"
  run rm -rf -- $partial
  partial.mkdir()
  run tar -x -f $archive_path -C $partial --strip-components=1
  run mv $partial $source
}

proc build() {
  fetch()
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: work, path: "/work"), host.Bind(source: root, path: "/repo")],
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
  let command = ["/bin/sh", "/repo/tools/kernel/build.sh", "/repo/kernel/virt-armv7.config"]
  host.logged(
    host.budgeted(host.admits(), "jf-kernel", "6G", "90m", host.container_argv(box, command)),
    fp"{cache}/logs/kernel-virt.log",
  )
  let image = fp"{work}/out-virt/arch/arm/boot/zImage"
  print f"{image} {hash.sha256(image)?.hex()}"
}

build()
