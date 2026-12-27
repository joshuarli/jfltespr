##! Fetches the locked kernel source of one board and builds that board's kernel.

use host
use registry

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let work = fp"{cache}/kernel"

## The compiler of each architecture. ARM64 uses the Clang that the locked Android tree carries.
pure toolchain(arch: registry.Arch) -> Map[Str] {
  if arch == .Arm { {CROSS_COMPILE: "arm-linux-gnueabihf-"} } else { {LLVM: "/clang/bin/"} }
}

cli main(board = "virt") {
  guard let kernel = registry.kernel(board) else {
    eprint f"unknown board {board}; one of {[entry.board for entry in registry.kernels()].join(", ")}"
    exit 2
  }

  let source = lock.kernels[kernel.source]
  let tree = f"linux-{kernel.source}"
  host.checked_out(source.url, source.commit, fp"{work}/{tree}")
  var binds = [
    host.Bind(source: work, path: "/work", writable: true),
    host.Bind(source: root, path: "/repo", writable: false),
  ]
  if kernel.arch != .Arm {
    let clang = fp"{cache}/grapheneos/prebuilts/clang/host/linux-x86/{lock.android.clang}"
    guard clang.exists()? else { fail f"{clang} is missing; run the sync task" }
    binds += [host.Bind(source: clang, path: "/clang", writable: false)]
  }
  # Samsung's kernel holds the firmware of the phone's infrared chip as a C array.
  if board == "jfltespr" {
    let samsung = lock.donors["lineage-kernel-jf"]
    host.checked_out(samsung.url, samsung.commit, fp"{work}/samsung")
  }
  var environment: Map[Str] = {
    PATH: "/usr/bin:/bin:/usr/sbin:/sbin",
    HOME: "/tmp",
    LANG: "C.UTF-8",
    ARCH: f"{kernel.arch}",
    KBUILD_OUTPUT: f"/work/out-{board}",
    KBUILD_BUILD_TIMESTAMP: source.build_timestamp,
    KBUILD_BUILD_VERSION: "1",
    KBUILD_BUILD_USER: "jfltespr",
    KBUILD_BUILD_HOST: "builder",
    KERNEL_BASE: kernel.base,
    KERNEL_BUILTIN: if kernel.builtin { "1" } else { "" },
    KERNEL_FRAGMENTS: kernel.fragments.join(" "),
    KERNEL_PATCHES: f"common {kernel.source}",
  }
  for {key, value} in toolchain(kernel.arch) { environment[key] = value }
  let box = host.Container(rootfs: fp"{cache}/rootfs", binds:, environment:, cwd: f"/work/{tree}", network: false)
  let command = ["/bin/sh", "/repo/tools/kernel/build.sh", board, "/repo", @kernel.goals]
  host.logged(
    host.budgeted(host.admits(), "jf-kernel", "6G", "90m", host.container_argv(box, command)),
    fp"{cache}/logs/kernel-{board}.log",
  )
  let image = registry.boot_directory(kernel, fp"{work}/out-{board}") / kernel.image
  print f"{image} {hash.sha256(image)?.hex()}"
}
