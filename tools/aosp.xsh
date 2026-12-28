##! The locked Android tree: signature-checked sync, and builds in a budgeted, network-less container.

use host
use layout
use registry

## The heap limit keeps Go tools from growing past the leaf, which would kill everything in it. Soong writes it into the analysis command, so a run with another limit analyzes again.
const GO_LIMIT = "9500MiB"

## Analyzing the product was killed at 8 GiB, and compiling the ARMv7 one with twelve jobs was killed at 14 GiB.
const MEMORY = "14G"
## A rule in `hardware/ril` runs this tool without declaring it, so analysis has to be told.
const UNDECLARED = "protoc-gen-nanopb"
const JOBS = 8
const USAGE = "usage: aosp.xsh sync | build [--symbols] TARGET [MODULE...]"

## Keep debug information, for finding a crash's source line. Such a build has its own output directory, because it shares no compiled file with a normal one.
let symbols = "--symbols" in args
let suffix = if symbols { "-symbols" } else { "" }
let words = [word for word in args if word != "--symbols"]

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let tree = fp"{cache}/grapheneos"

## The whole device, with the host tools that pack and drive its images.
pure defaults(target: registry.Target) -> List[Str] {
  [f"{target.product}_generated_device", @target.modules]
}

proc container(network: Bool, environment: Map[Str], extra: List[host.Bind]) -> Result[host.Container, Error] {
  fp"{cache}/tmp".mkdir()
  var values: Map[Str] = {
    PATH: "/usr/sbin:/usr/bin:/sbin:/bin",
    HOME: "/work/home",
    LANG: "C.UTF-8",
    USER: "jfltespr",
    TMPDIR: "/tmp",
  }
  for {key, value} in environment { values[key] = value }
  host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: cache, path: "/work", writable: true), host.Bind(source: fp"{cache}/tmp", path: "/tmp", writable: true), @extra],
    environment: values,
    cwd: "/work/grapheneos",
    network:,
  )
}

proc inside(network: Bool, command: List[Str], log: Str) {
  let argv = host.container_argv(container(network, {}, [])?, command)
  host.logged(argv, fp"{cache}/logs/{log}.log")
}

## Fetch the manifest at the locked tag, check who signed it and that it is the locked commit, then fetch every project.
proc sync() {
  tree.mkdir()
  fp"{cache}/home".mkdir()
  fp"{cache}/keys".mkdir()
  fp"{cache}/keys/manifest_signers".write_atomic(fp"{root}/manifests/allowed_signers".read_text()?)
  let identity: Map[Str] = {"user.name": "jfltespr", "user.email": "builder@localhost", "color.ui": "false"}
  for {key, value} in identity {
    inside(false, ["git", "config", "--global", key, value], "sync")
  }

  let tag = lock.android.tag
  inside(
    true,
    [
      "repo",
      "init",
      "-u",
      lock.android.manifest,
      "-b",
      f"refs/tags/{tag}",
      "--depth=1",
      "--no-clone-bundle",
    ],
    "sync",
  )
  let manifests = "/work/grapheneos/.repo/manifests"
  inside(
    false,
    ["git", "-C", manifests, "-c", "gpg.ssh.allowedSignersFile=/work/keys/manifest_signers", "verify-tag", tag],
    "sync",
  )
  let have = run.text git -C ${fp"{tree}/.repo/manifests"} rev-parse HEAD
  guard have.trim() == lock.android.commit else {
    fail f"manifest {tag} is {have.trim()}, not the locked {lock.android.commit}"
  }

  let local = fp"{tree}/.repo/local_manifests"
  local.mkdir()
  fp"{local}/jfltespr.xml".write_atomic(fp"{root}/manifests/local.xml".read_text()?)
  inside(
    true,
    ["repo", "sync", "-c", "--no-tags", "--no-clone-bundle", "--optimized-fetch", "--prune", "-j8"],
    "sync",
  )
  print f"synced {tag}"
}

## Leave exactly TARGET's patches applied. `applied-patches.json` holds the text of what is applied, so an edited patch can still be reversed.
proc apply_patches(target: registry.Target) {
  let record = fp"{cache}/applied-patches.json"
  var applied: List[Str] = if record.exists() { json.read(record)?.require()? } else { [] }
  let wanted = [
    entry.path.read_text()?
    for directory in [@target.patches, @if symbols { [] } else { ["lean"] }]
    for entry in fs.children(fp"{root}/patches/{directory}")? |> sort-by .name
  ]
  return when applied == wanted
  let scratch = fp"{cache}/tmp/current.patch"
  while ! applied.is_empty() {
    scratch.write(applied[-1])
    run git -C $tree apply --reverse $scratch
    applied = applied[..applied.len() - 1]
    record.write_atomic(json.encode(applied)?)
  }

  for text in wanted {
    scratch.write(text)
    run git -C $tree apply $scratch
    applied += [text]
    record.write_atomic(json.encode(applied)?)
  }
}

## The directories that make up TARGET's product, with its kernel. The emulator product is in the tree already.
proc product_binds(target: registry.Target) -> Result[List[host.Bind], Error] {
  guard let board = target.kernel else { return Ok([]) }
  guard let kernel = registry.kernel(board) else { fail f"{target.name} names the unknown kernel {board}" }
  let inside = "/work/grapheneos/device/jfltespr"
  let sources = [
    host.Bind(source: entry.path, path: f"{inside}/{entry.name}", writable: false)
    for entry in fs.children(fp"{root}/device")?
  ]
  let boot = registry.boot_directory(kernel, fp"{cache}/kernel/out-{board}")
  let firmware = if ! layout.firmware(root, board)?.packaged.is_empty() {
    [host.Bind(source: fp"{cache}/firmware/{board}", path: f"{inside}/firmware", writable: false)]
  } else { [] }
  Ok([@sources, host.Bind(source: boot, path: f"{inside}/kernel", writable: false), @firmware])
}

## Build MODULES. Soong analyzes the product's packages, MODULES and what those need.
## `droid` stands for the product's packages. Without it Soong leaves every package that nothing else names out of the images, and reports no error.
proc soong(target: registry.Target, modules: List[Str]) {
  let out = fp"{cache}/out/{target.output}{suffix}"
  out.mkdir()
  fp"{tree}/out".mkdir()
  let devices = product_binds(target)?
  let environment: Map[Str] = {
    BUILD_DATETIME: lock.android.build_datetime,
    CLANG_DEFAULT_DEBUG_LEVEL: if symbols { "debug_level_g" } else { "debug_level_0" },
    BUILD_NUMBER: lock.android.build_number,
    BUILD_USERNAME: "jfltespr",
    BUILD_HOSTNAME: "builder",
    GOMEMLIMIT: GO_LIMIT,
    NINJA_HIGHMEM_NUM_JOBS: "1",
    SOONG_INCREMENTAL_ANALYSIS: "false",
    SOONG_NINJA: "ninja",
    SOONG_PARTIAL_ANALYSIS: ["droid", UNDECLARED, @modules].join(","),
  }
  let box = container(false, environment, [host.Bind(source: out, path: "/work/grapheneos/out", writable: true), @devices])?
  let command = [
    "build/soong/soong_ui.bash",
    "--make-mode",
    "--soong-only",
    f"TARGET_PRODUCT={target.product}",
    f"TARGET_RELEASE={lock.android.release_config}",
    "TARGET_BUILD_VARIANT=userdebug",
    f"-j{JOBS}",
    @modules,
  ]
  let argv = host.budgeted(host.admits(), "jf-aosp", MEMORY, "90m", host.container_argv(box, command))
  host.logged(argv, fp"{cache}/logs/{target.name}.log")
}

## Fails unless the phone's boot image has a ramdisk and the header its bootloader needs. Soong builds an image without them and reports success.
proc check_boot_image(target: registry.Target, rules: layout.Layout) {
  let out = host.Bind(source: fp"{cache}/out/{target.output}{suffix}", path: "/work/grapheneos/out", writable: false)
  let argv = host.container_argv(
    container(false, {}, [out])?,
    [
      "python3",
      "system/tools/mkbootimg/unpack_bootimg.py",
      "--boot_img",
      f"out/target/product/{target.device}/boot.img",
      "--out",
      "/tmp/boot",
    ],
  )
  let header = run.text @argv
  for expected in rules.header {
    guard expected in header else { fail f"boot.img lacks '{expected}':\n{header}" }
  }
  guard "ramdisk size: 0\n" not in header else { fail "boot.img has no ramdisk" }
}

## One boot image for each display panel, in `phone/TARGET` in the cache, or `phone/TARGET-symbols`.
proc pack_panels(target: registry.Target, panels: List[Str]) {
  guard let kernel = registry.kernel(target.kernel ?? "") else { fail f"{target.name} has no kernel" }
  let repository = host.Bind(source: root, path: "/repo", writable: false)
  let command = [
    "/bin/sh",
    "/repo/tools/phone/panels.sh",
    f"/work/out/{target.output}{suffix}/target/product/{target.device}/boot.img",
    f"/work/out/{target.output}{suffix}/host/linux-x86/bin",
    f"{registry.boot_directory(kernel, fp"/work/kernel/out-{kernel.board}")}",
    f"/work/phone/{target.name}{suffix}",
    @panels,
  ]
  host.logged(host.container_argv(container(false, {}, [repository])?, command), fp"{cache}/logs/{target.name}-panels.log")
}

proc build(target: registry.Target, modules: List[Str]) {
  apply_patches(target)
  soong(target, modules)
  # Ninja has these dependency files of the C and C++ compiler in its own database and is told to keep them anyway.
  run find ${fp"{cache}/out/{target.output}{suffix}/soong/.intermediates"} -name "*.o.d" -delete
  # Soong keeps two or three copies of every image and all their files here, 5 to 6 GB for each product. The finished images are in target/product; only assemble_emulator.sh takes a ramdisk from here.
  let staging = fp"{cache}/out/{target.output}{suffix}/soong/.intermediates/build/soong/fsgen"
  if staging.exists()? { run find $staging -mindepth 1 -maxdepth 1 -name f"{target.product}_generated_*" ! -name "*_ramdisk_image" -exec rm -rf "{}" "+" }
  if let rules = layout.layout(target.name) {
    check_boot_image(target, rules)
    if ! rules.panels.is_empty() { pack_panels(target, rules.panels) }
  }
  print f"built {modules.join(" ")} for {target.name}"
}

if words.is_empty() {
  eprint $USAGE
  exit 2
}

if args == ["sync"] {
  sync()
  exit 0
}

if words[0] == "build" and words.len() > 1 {
  guard let target = registry.find(words[1]) else {
    eprint f"unknown target {words[1]}; one of {registry.names()}"
    exit 2
  }

  build(target, if words.len() > 2 { words[2..] } else { defaults(target) })
  exit 0
}

eprint $USAGE
exit 2
