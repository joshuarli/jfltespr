##! The locked Android tree: signature-checked sync, and builds in a budgeted, network-less container.

use host

enum Target: Str { VirtualX86 = "virtual-x86_64", VirtualArm = "virtual-armv7", Phone = "jfltespr" }

## The heap limit keeps Go tools from growing past the leaf, which would kill everything in it. Soong writes it into the analysis command, so a run with another limit analyzes again.
const GO_LIMIT = "9500MiB"

## Analyzing the product was killed at 8 GiB, and compiling the ARMv7 one with twelve jobs was killed at 14 GiB.
const MEMORY = "14G"
## A rule in `hardware/ril` runs this tool without declaring it, so analysis has to be told.
const UNDECLARED = "protoc-gen-nanopb"
const JOBS = 8
const USAGE = "usage: aosp.xsh sync | build TARGET [MODULE...]"

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let tree = fp"{cache}/grapheneos"

pure product(target: Target) -> Str {
  match target {
    VirtualX86 => "sdk_phone64_x86_64"
    VirtualArm => "jfltespr_virt_arm"
    Phone => "jfltespr_phone"
  }
}

## The whole device, and for the emulator product the host tools that pack and drive its images.
pure defaults(target: Target) -> List[Str] {
  let device = f"{product(target)}_generated_device"
  match target {
    VirtualX86 => [device, "adb", "sgdisk"]
    VirtualArm => [device, "sgdisk"]
    Phone => [device]
  }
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

## Every build carries `patches/build`, which changes only build tools; the ARMv7 ones also carry `patches/framework`, so the emulator product stays unmodified GrapheneOS.
pure patch_sets(target: Target) -> List[Str] {
  match target {
    VirtualX86 => ["build"]
    VirtualArm | Phone => ["build", "framework"]
  }
}

## Leave exactly TARGET's patches applied. `applied-patches.json` holds the text of what is applied, so an edited patch can still be reversed.
proc apply_patches(target: Target) {
  let record = fp"{cache}/applied-patches.json"
  var applied: List[Str] = if record.exists() { json.read(record)?.require()? } else { [] }
  let wanted = [
    entry.path.read_text()?
    for directory in patch_sets(target)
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

## The directories that make up the product in DEVICE, with the kernel built for BOARD.
pure product_binds(device: Str, board: Str) -> List[host.Bind] {
  let inside = "/work/grapheneos/device/jfltespr"
  [
    host.Bind(source: fp"{root}/device/common", path: f"{inside}/common", writable: false),
    host.Bind(source: fp"{root}/device/{device}", path: f"{inside}/{device}", writable: false),
    host.Bind(source: fp"{cache}/kernel/out-{board}/arch/arm/boot", path: f"{inside}/kernel", writable: false),
  ]
}

## Build MODULES. Soong analyzes the product's packages, MODULES and what those need.
## `droid` stands for the product's packages. Without it Soong leaves every package that nothing else names out of the images, and reports no error.
proc soong(target: Target, modules: List[Str]) {
  let out = fp"{cache}/out/{target}"
  out.mkdir()
  fp"{tree}/out".mkdir()
  let devices = match target {
    VirtualX86 => []
    VirtualArm => product_binds("virt_arm", "virt")
    Phone => product_binds("jfltespr", "jfltespr")
  }
  let environment: Map[Str] = {
    BUILD_DATETIME: lock.android.build_datetime,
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
    f"TARGET_PRODUCT={product(target)}",
    f"TARGET_RELEASE={lock.android.release_config}",
    "TARGET_BUILD_VARIANT=userdebug",
    f"-j{JOBS}",
    @modules,
  ]
  let argv = host.budgeted(host.admits(), "jf-aosp", MEMORY, "90m", host.container_argv(box, command))
  host.logged(argv, fp"{cache}/logs/{target}.log")
}

## Fails unless the phone's boot image has a ramdisk and the addresses its bootloader needs. Soong builds an image without them and reports success.
proc check_boot_image() {
  let out = host.Bind(source: fp"{cache}/out/jfltespr", path: "/work/grapheneos/out", writable: false)
  let argv = host.container_argv(
    container(false, {}, [out])?,
    ["python3", "system/tools/mkbootimg/unpack_bootimg.py", "--boot_img", "out/target/product/jfltespr/boot.img", "--out", "/tmp/boot"],
  )
  let header = run.text @argv
  for expected in ["kernel load address: 0x80208000", "ramdisk load address: 0x82200000", "kernel tags load address: 0x80200100", "page size: 2048"] {
    guard expected in header else { fail f"boot.img lacks '{expected}':\n{header}" }
  }
  guard "ramdisk size: 0\n" not in header else { fail "boot.img has no ramdisk" }
}

proc build(target: Target, modules: List[Str]) {
  apply_patches(target)
  soong(target, modules)
  if target == .Phone { check_boot_image() }
  print f"built {modules.join(" ")} for {target}"
}

if args.is_empty() {
  eprint $USAGE
  exit 2
}

if args[0] == "sync" and args.len() == 1 {
  sync()
  exit 0
}

if args[0] == "build" and args.len() > 1 {
  guard let target = args[1].require(Target) else {
    eprint f"unknown target {args[1]}; one of virtual-x86_64, virtual-armv7, jfltespr"
    exit 2
  }

  build(target, if args.len() > 2 { args[2..] } else { defaults(target) })
  exit 0
}

eprint $USAGE
exit 2
