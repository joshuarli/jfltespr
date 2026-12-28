##! Checks a phone's finished images without the phone: takes them apart in the build container and compares what is inside with what the phone, its bootloader and this project's rules need. Prints one line for each check and writes them to `inspect/TARGET/report.json` in the cache.

use host
use layout
use registry

type Check = {name: Str, passed: Bool, detail: Str}
type Symbols = {programs: Int, missing: List[Str]}

let root = host.repository()?
let cache = host.cache()?
let clang = host.lock(root)?.android.clang

proc unpack(target: registry.Target, rules: layout.Layout, board: Str, place: Path) {
  run rm -rf -- $place
  place.parent().mkdir()
  let product = f"/work/out/{target.output}/target/product/{target.device}"
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: cache, path: "/work", writable: true), host.Bind(source: root, path: "/repo", writable: false)],
    environment: {PATH: "/usr/sbin:/usr/bin:/sbin:/bin", HOME: "/tmp", LANG: "C.UTF-8", TMPDIR: "/work/tmp"},
    cwd: "/work",
    network: false,
  )
  let intermediates = f"/work/out/{target.output}/soong/.intermediates"
  let command = [
    "/bin/sh",
    "/repo/tools/inspect/unpack.sh",
    product,
    f"/work/out/{target.output}/host/linux-x86/bin",
    f"/work/phone/{target.name}",
    f"/work/kernel/out-{board}",
    f"/work/inspect/{target.name}",
    intermediates,
    f"/work/grapheneos/prebuilts/clang/host/linux-x86/{clang}",
    f"/work/phone/{target.name}/symbols",
  ]
  host.logged(host.budgeted(host.admits(), "jf-inspect", "4G", "90m", host.container_argv(box, command)), fp"{cache}/logs/{target.name}-inspect.log")
}

pure checked(name: Str, wrong: List[Str], right: Str) -> Check {
  Check(name:, passed: wrong.is_empty(), detail: if wrong.is_empty() { right } else { wrong.join("; ") })
}

## The boot image PARTS, for the display panel PANEL, against what the bootloader accepts.
proc boot_image(parts: Path, rules: layout.Layout, panel: Str) -> Result[List[Check], Error] {
  let name = parts.name()
  let header = fp"{parts}/header".read_text()?
  let missing = [f"no '{line}'" for line in rules.header if line not in header]
  let size = fp"{parts}/size".read_text()?.trim() as Int
  let trees = [entry.name for entry in fs.children(parts)? if entry.name.ends_with(".dts")]
  let compatible = if trees.len() == 1 {
    [line.trim() for line in fp"{parts}/{trees[0]}".read_lines()? if line.trim().starts_with("compatible = ")][0]
  } else { "" }
  let wanted = rules.compatible.replace("PANEL", with: panel)
  let stage = [file for file in ["init", f"system/etc/fstab.{rules.hardware}"] if ! fp"{parts}/files/{file}".exists()? and ! (fp"{parts}/files/{file}".is_symlink() ?? false)]
  Ok([
    checked(f"{name}: header", missing, "page size and addresses as the bootloader expects"),
    checked(
      f"{name}: size",
      if size <= rules.boot { [] } else { [f"{size} bytes do not fit {rules.boot}"] },
      f"{size} of {rules.boot} bytes",
    ),
    checked(
      f"{name}: round trip",
      if fp"{parts}/round-trip".read_text()?.trim() == "same" { [] } else { ["packing the parts again gives another image"] },
      "unpacked and packed again without a change",
    ),
    checked(
      f"{name}: device tree",
      if f"\"{wanted}\"" in compatible { [] } else { [f"{trees.len()} trees, not one for {wanted}: {compatible}"] },
      compatible,
    ),
    checked(f"{name}: ramdisk", [f"no {file}" for file in stage], "has init and the first-stage fstab"),
  ])
}

proc partitions(place: Path, rules: layout.Layout) -> Result[Check, Error] {
  var wrong: List[Str] = []
  var right: List[Str] = []
  var total = 0
  for line in fp"{place}/sizes".read_lines()? {
    let fields = line.fields()
    let size = fields[1] as Int
    total += size
    match rules.partitions.get(fields[0]) {
      Ok(limit) => {
        right += [f"{fields[0]} {size} of {limit}"]
        if size > limit { wrong += [f"{fields[0]} has {size} bytes, more than its {limit}"] }
      }
      Err(_) => if rules.shared == null { wrong += [f"{fields[0]} has no partition"] }
    }
  }
  if rules.shared != null {
    right += [f"{total} of {rules.shared ?? 0} together"]
    if total > (rules.shared ?? 0) { wrong += [f"{total} bytes together, more than {rules.shared ?? 0}"] }
  }
  checked("partitions", wrong, right.join(", "))
}

## The logical partitions that the boot image PARTS mounts at the first stage, against those the super image holds.
proc logical(place: Path, parts: Path, rules: layout.Layout) -> Result[Check, Error] {
  let names = fp"{place}/logical"
  let held = if names.exists()? { names.read_lines()? } else { [] }
  let mounted = [
    line.fields()[0]
    for line in fp"{parts}/files/system/etc/fstab.{rules.hardware}".read_lines()?
    if line.fields().len() > 4 and "logical" in line.fields()[4].split(",")
  ]
  let wrong = [f"{name} is mounted and not in the super image, which has {held.join(", ")}" for name in mounted if name not in held]
  checked(f"{parts.name()}: logical partitions", wrong, f"{mounted.len()} mounted, all in the super image")
}

## Every file below a `firmware` directory, against the manifest. Any other firmware in the images came from somewhere unrecorded.
proc firmware(place: Path, board: Str) -> Result[Check, Error] {
  let manifest = layout.firmware(root, board)?
  let vendor = fp"{place}/root/vendor/firmware"
  var wrong: List[Str] = []
  for file in manifest.packaged {
    let found = fp"{vendor}/{file.path}"
    if ! found.exists()? { wrong += [f"{file.path} is missing"]; continue }
    if hash.sha256(found)?.hex() != file.sha256 { wrong += [f"{file.path} is not the locked file"] }
  }
  let known = [file.path for file in manifest.packaged]
  if vendor.exists()? {
    for entry in fs.walk(vendor, gitignore: false, hidden: true)? |> where .kind == "file" {
      let relative = f"{entry.path}".split("/vendor/firmware/")[1]
      # A copy of the manifest keeps the mount point of the phone's own firmware in the image.
      continue when hash.sha256(entry.path)? == hash.sha256(fp"{root}/device/{board}/firmware.json")?
      if relative not in known { wrong += [f"{relative} is not in the manifest"] }
    }
  }
  checked("firmware", wrong, f"{known.len()} files, all with the locked hash; {manifest.on_the_phone.len()} more come from the phone")
}

## The packages in the images against the list of the virtual phone, which runs the same product.
proc packages(place: Path) -> Result[Check, Error] {
  let excluded = [line.trim().split("\"")[1] for line in fp"{root}/device/common/Android.bp".read_lines()? if line.trim().starts_with("\"") and line.trim().ends_with("\",")]
  var found: List[Str] = []
  for partition in ["system/system", "system/system/system_ext", "system/system/product", "system_ext", "product", "vendor"] {
    for kind in ["app", "priv-app"] {
      let directory = fp"{place}/root/{partition}/{kind}"
      if directory.exists()? { found += [entry.name for entry in fs.children(directory)?] }
    }
  }
  let present = [name for name in excluded if name in found]
  checked(
    "packages",
    [@[f"{name} is excluded" for name in present], @if found.len() < 20 { [f"only {found.len()} packages"] } else { [] }],
    f"{found.len()} packages, none of the {excluded.len()} excluded ones",
  )
}

## Android finds system_ext and product at the root: mounted from their own images, or linked to where the system image holds them.
proc roots(place: Path) -> Result[Check, Error] {
  var wrong: List[Str] = []
  for name in ["product", "system_ext"] {
    continue when fp"{place}/root/{name}".exists()?
    let link = fp"{place}/root/system/{name}"
    let target = if link.is_symlink() ?? false { link.readlink()?.display() } else { "an empty directory" }
    if target != f"/system/{name}" { wrong += [f"/{name} is {target}, and no image is mounted there"] }
  }
  checked("roots", wrong, "product and system_ext are where Android looks for them")
}

## The lists of absent features. A product whose package list has the WebView must hold it and not call it absent; any other must not hold it.
proc features(place: Path, target: registry.Target) -> Result[Check, Error] {
  let listed = fp"{root}/device/{target.device}/packages.txt"
  let webview = if listed.exists()? { "package:app.vanadium.webview" in listed.read_lines()? } else { false }
  var declared = 0
  var wrong: List[Str] = []
  let provider = [entry.path for entry in fs.walk(fp"{place}/root", gitignore: false, hidden: true)? if entry.name == "TrichromeWebView.apk"]
  if webview and provider.is_empty() { wrong += ["the image lacks the WebView"] }
  if ! webview and ! provider.is_empty() { wrong += ["the image holds a WebView"] }
  for name in ["exclusions", "no_webview"] {
    let source = fp"{root}/device/common/{name}.xml".read_text()?
    let installed = fp"{place}/root/vendor/etc/permissions/jfltespr_{name}.xml"
    if webview and name == "no_webview" {
      if installed.exists()? { wrong += [f"the image has {name}.xml, which denies its WebView"] }
      continue
    }
    declared += [line for line in source.lines() if "<unavailable-feature" in line].len()
    if ! installed.exists()? or installed.read_text()? != source { wrong += [f"the image lacks {name}.xml, a list of absent features"] }
  }
  checked("features", wrong, f"{declared} declared absent")
}

## Whether the image holds the libraries of the driver that draws, and lets the processes that draw make memory executable only for SwiftShader, which needs it.
proc drawing(place: Path, rules: layout.Layout) -> Result[Check, Error] {
  let vendor = fp"{place}/root/vendor"
  let swiftshader = rules.drawing == .SwiftShader
  let driver = ["egl/libEGL_mesa.so", "egl/libGLESv2_mesa.so", "hw/gralloc.minigbm.so", "libgallium_dri.so"]
  var wrong: List[Str] = []
  if fp"{vendor}/lib64/hw/vulkan.pastel.so".exists()? or fp"{vendor}/lib/hw/vulkan.pastel.so".exists()? {
    if ! swiftshader { wrong += ["the image holds SwiftShader"] }
  } else if swiftshader { wrong += ["the image lacks SwiftShader"] }
  if ! swiftshader { wrong += [f"the image lacks {name}" for name in driver if ! fp"{vendor}/lib64/{name}".exists()?] }
  let suffix = if swiftshader { "angle" } else { "mesa" }
  if f"ro.hardware.egl={suffix}" not in fp"{vendor}/build.prop".read_lines()? { wrong += [f"ro.hardware.egl is not {suffix}"] }
  let allowed = [
    line
    for policy in [fp"{place}/root/system/system/etc/selinux/plat_sepolicy.cil", fp"{vendor}/etc/selinux/vendor_sepolicy.cil"]
    for line in policy.read_lines()?
    if "execmem" in line and [name for name in ["bootanim", "surfaceflinger", "system_server", "zygote"] if line.starts_with(f"(allow {name} ") or line.starts_with(f"(allow {name}_")].len() > 0
  ]
  if swiftshader and allowed.is_empty() { wrong += ["no process that draws may make memory executable"] }
  if ! swiftshader and ! allowed.is_empty() { wrong += [f"processes that draw may make memory executable: {allowed.join(" ")}"] }
  checked("drawing", wrong, if swiftshader { "SwiftShader, with its exception for executable memory" } else { "Mesa, and no exception for executable memory" })
}

## Libraries that a program names and no image or package holds.
proc libraries(place: Path) -> Result[Check, Error] {
  var held: Map[Bool] = {}
  for tree in ["root", "apex"] {
    for entry in fs.walk(fp"{place}/{tree}", gitignore: false, hidden: true)? { held[entry.name] = true }
  }
  let lines = fp"{place}/needed".read_lines()?
  var wrong: Map[Str] = {}
  for line in lines {
    let fields = line.split(" ")
    if held.get(fields[1]) is Err(_) { wrong[fields[1]] = fields[0].split("/inspect/")[1] }
  }
  checked("libraries", [f"{key} is missing, which {value} needs" for {key, value} in wrong], f"{lines.len()} references, all present")
}

## Programs that the vendor side has init start and that are missing. The system side is Android's own and runs in the virtual phones.
## Android defines some services once for each word size and starts the one that fits, so one of the pair is enough.
proc services(place: Path) -> Result[Check, Error] {
  let packages = [entry.name.replace(".apex", with: "") for entry in fs.children(fp"{place}/root/vendor/apex")?]
  let sources = [fp"{place}/root/vendor/etc/init", @[fp"{place}/apex/{name}/etc" for name in packages if fp"{place}/apex/{name}/etc".exists()?]]
  var held: Map[Bool] = {}
  var programs: Map[Str] = {}
  for source in sources {
    for entry in fs.walk(source, gitignore: false, hidden: true)? |> where .kind == "file" {
      continue unless entry.name.ends_with("rc")
      for line in entry.path.read_lines()? {
        let fields = line.fields()
        continue unless fields.len() >= 3 and fields[0] == "service"
        let program = fields[2]
        let real = if program.starts_with("/system/") {
          fp"{place}/root/system{program}"
        } else if program.starts_with("/apex/") {
          fp"{place}{program}"
        } else {
          fp"{place}/root{program}"
        }
        let name = fields[1].replace("32", with: "").replace("64", with: "")
        programs[name] = program
        if real.exists()? or (real.is_symlink() ?? false) { held[name] = true }
      }
    }
  }
  let wrong = [f"{key} starts {value}, which is missing" for {key, value} in programs if held.get(key) is Err(_)]
  checked("services", wrong, f"{[key for {key, value: _} in programs].len()} on the vendor side, each with its program")
}

## Symbols for every native program, to read a crash log of exactly these images with. Once Soong's files are gone they cannot be made again.
proc symbols(place: Path) -> Result[Check, Error] {
  let report: Symbols = json.read(fp"{place}/symbols.json")?.require()?
  # What these hold was delivered without symbols, so no build here can have them.
  let delivered = fp"{root}/tools/inspect/without_symbols.txt".read_lines()?
  let lost = [name for name in report.missing if [part for part in delivered if part in name].is_empty()]
  let kept = report.programs - report.missing.len()
  checked("symbols", lost, f"kept for {kept} of {report.programs} programs, the kernel included; the others are in {delivered.join(", ")}")
}

proc interfaces(place: Path) -> Result[Check, Error] {
  let text = fp"{place}/vintf".read_text()?.trim()
  checked("interfaces", if text.lines()[-1] == "COMPATIBLE" { [] } else { [text] }, "Android and the vendor side accept each other's interfaces")
}

cli main(name: Str) {
  guard let target = registry.find(name) else { fail f"unknown target {name}; one of {registry.names()}" }
  guard let rules = layout.layout(target.name) else { fail f"{name} is not a phone" }
  guard let board = target.kernel else { fail f"{name} has no kernel" }
  let place = fp"{cache}/inspect/{target.name}"
  unpack(target, rules, board, place)
  var checks: List[Check] = []
  let images = fs.children(fp"{place}/boot")? |> sort-by .name
  let expected = if rules.panels.is_empty() { 1 } else { rules.panels.len() }
  if images.len() != expected { checks += [Check(name: "boot images", passed: false, detail: f"{images.len()}, not {expected}")] }
  for image in images {
    checks += boot_image(image.path, rules, image.name.split("-")[-1])?
    checks += [logical(place, image.path, rules)?]
  }
  checks += [
    partitions(place, rules)?,
    firmware(place, board)?,
    roots(place)?,
    packages(place)?,
    features(place, target)?,
    drawing(place, rules)?,
    libraries(place)?,
    services(place)?,
    symbols(place)?,
    interfaces(place)?,
  ]
  for check in checks { print f"{if check.passed { "PASS" } else { "FAIL" }} {check.name}: {check.detail}" }
  fp"{place}/report.json".write(json.encode({target: target.name, hardware: "not tested", checks: checks})?)
  exit 1 unless checks |> all { .passed }
}
