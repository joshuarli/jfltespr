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

type Patch = {name: Str, sha256: Str}

type Artifact = {name: Str, bytes: Int, sha256: Str}

type Receipt = {
  board: Str,
  version: Str,
  tree: Str,
  clang: Str?,
  patches: List[Patch],
  fragments: List[Patch],
  config_sha256: Str,
  options: Int,
  symbols: Int,
  artifacts: List[Artifact],
}

proc digest(path: Path) [fs, error] -> Result[Str, Error] { Ok(hash.sha256(path)?.hex()) }

## What went into BOARD's kernel and what came out, as `receipt.json` beside the build.
proc receipt(kernel: registry.Kernel, source: host.Kernel, out: Path) {
  let boot = registry.boot_directory(kernel, out)
  let config = fp"{out}/.config"
  let record = Receipt(
    board: kernel.board,
    version: source.version,
    tree: source.tree,
    clang: if kernel.arch == .Arm { null } else { lock.android.clang },
    patches: [
      Patch(name: f"{directory}/{entry.name}", sha256: digest(entry.path)?)
      for directory in ["common", kernel.source] if fp"{root}/patches/kernel/{directory}".exists()?
      for entry in fs.children(fp"{root}/patches/kernel/{directory}")? |> sort-by .name
    ],
    fragments: [Patch(name:, sha256: digest(fp"{root}/kernel/{name}.config")?) for name in kernel.fragments],
    config_sha256: digest(config)?,
    options: [line for line in config.read_lines()? if line.starts_with("CONFIG_")].len(),
    symbols: fp"{out}/System.map".read_lines()?.len(),
    artifacts: [
      Artifact(name: entry.name, bytes: entry.size, sha256: digest(entry.path)?)
      for entry in fs.children(boot)? |> sort-by .name
      if entry.name.starts_with("Image") or entry.name.starts_with("zImage")
    ],
  )
  fp"{out}/receipt.json".write_atomic(json.encode(record)?)
}

cli main(board = "virt") {
  guard let kernel = registry.kernel(board) else {
    eprint f"unknown board {board}; one of {[entry.board for entry in registry.kernels()].join(", ")}"
    exit 2
  }

  let source = lock.kernels[kernel.source]
  let tree = f"linux-{kernel.source}"
  host.merged(source, fp"{work}/{tree}")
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
    # The generator of the Adreno register headers prints a set in the order Python hashes it.
    PYTHONHASHSEED: "0",
    KERNEL_BASE: kernel.base,
    KERNEL_BUILTIN: if kernel.builtin { "1" } else { "" },
    KERNEL_FRAGMENTS: kernel.fragments.join(" "),
    KERNEL_PATCHES: f"common {kernel.source}",
  }
  for {key, value} in toolchain(kernel.arch) { environment[key] = value }
  let box = host.Container(rootfs: fp"{cache}/rootfs", binds:, environment:, cwd: f"/work/{tree}", network: false)
  let command = ["/bin/sh", "/repo/tools/kernel/build.sh", board, "/repo", @kernel.goals]
  host.logged(
    host.budgeted(host.admits(), "jf-kernel", "12G", "90m", host.container_argv(box, command)),
    fp"{cache}/logs/kernel-{board}.log",
  )
  receipt(kernel, source, fp"{work}/out-{board}")
  let image = registry.boot_directory(kernel, fp"{work}/out-{board}") / kernel.image
  print f"{image} {hash.sha256(image)?.hex()}"
}
