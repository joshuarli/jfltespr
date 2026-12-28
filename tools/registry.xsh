##! Every build target and kernel this repository knows: the one place that maps a name to its architecture, sources, patches and artifacts.

## A processor architecture, named as the kernel names it.
export enum Arch: Str { Arm = "arm", Arm64 = "arm64", X86 = "x86_64" }

## How a target's images are packed for whatever starts them: the Android emulator, QEMU without a bootloader, or a phone's own bootloader.
export enum Packaging: Str { Emulator = "emulator", Qemu = "qemu", BootImage = "boot-image" }

## One kernel build. SOURCE names an entry of `kernels` in the source lock. FRAGMENTS are files in `kernel/` laid over BASE, the source's own configuration.
## With BUILTIN every driver BASE builds as a module is dropped unless a fragment asks for it. IMAGE is what the bootloader or QEMU loads, below the architecture's boot directory.
export type Kernel = {
  board: Str,
  source: Str,
  arch: Arch,
  base: Str,
  builtin: Bool,
  fragments: List[Str],
  goals: List[Str],
  image: Str,
}

## A screen, held upright.
export type Screen = {width: Int, height: Int}

## One Android product. DEVICE is its directory in `device/` and its name in Android's build output. PATCHES are directories in `patches/`, applied in this order. `lean` leaves out debug information. MODULES are host tools built with it. OUTPUT is its directory below `out` in the cache; targets compiled for the same processor share one, where Soong keeps each device's images apart. MODEL is the phone it may be written to. MEMORY, in MiB, and SCREEN, in pixels, are the least a real phone has, or what a virtual one is given.
export type Target = {
  name: Str,
  arch: Arch,
  product: Str,
  device: Str,
  kernel: Str?,
  patches: List[Str],
  modules: List[Str],
  output: Str,
  packaging: Packaging,
  model: Str?,
  memory: Int,
  screen: Screen,
}

## The device trees of one phone sold with different display panels, by panel.
export const WHYRED_PANELS = ["tianma", "shenchao"]

## Every kernel.
export pure kernels() -> List[Kernel] {
  [
    Kernel(
      board: "virt",
      source: "apq8064",
      arch: .Arm,
      base: "multi_v7_defconfig",
      builtin: false,
      fragments: ["android", "android-arm", "virtio", "virt"],
      goals: ["zImage"],
      image: "zImage",
    ),
    Kernel(
      board: "jfltespr",
      source: "apq8064",
      arch: .Arm,
      base: "qcom-apq8064_defconfig",
      builtin: true,
      fragments: ["android", "android-arm", "builtin", "jfltespr"],
      goals: ["zImage", "qcom/qcom-apq8064-samsung-jfltespr.dtb"],
      image: "zImage-dtb",
    ),
    Kernel(
      board: "virt-arm64",
      source: "sdm660",
      arch: .Arm64,
      base: "sdm660_defconfig",
      builtin: true,
      fragments: ["android", "android-arm64", "builtin", "virtio", "virt-arm64"],
      goals: ["Image"],
      image: "Image",
    ),
    Kernel(
      board: "whyred",
      source: "sdm660",
      arch: .Arm64,
      base: "sdm660_defconfig",
      builtin: true,
      fragments: ["android", "android-arm64", "builtin", "whyred"],
      goals: ["Image.gz", @[f"qcom/sdm636-xiaomi-whyred-{panel}.dtb" for panel in WHYRED_PANELS]],
      image: "Image.gz-dtb-tianma",
    ),
  ]
}

## Every target.
export pure all() -> List[Target] {
  [
    Target(
      name: "virtual-x86_64",
      arch: .X86,
      product: "sdk_phone64_x86_64",
      device: "emu64x",
      kernel: null,
      patches: ["build", "lean"],
      modules: ["adb", "sgdisk"],
      output: "virtual-x86_64",
      packaging: .Emulator,
      model: null,
      memory: 2048,
      screen: Screen(width: 720, height: 1280),
    ),
    Target(
      name: "virtual-armv7",
      arch: .Arm,
      product: "jfltespr_virt_arm",
      device: "virt_arm",
      kernel: "virt",
      patches: ["build", "mainline", "product", "armv7", "lean"],
      modules: ["sgdisk"],
      output: "armv7",
      packaging: .Qemu,
      model: null,
      memory: 2048,
      screen: Screen(width: 720, height: 1280),
    ),
    Target(
      name: "virtual-arm64",
      arch: .Arm64,
      product: "jfltespr_virt_arm64",
      device: "virt_arm64",
      kernel: "virt-arm64",
      patches: ["build", "mainline", "product", "lean"],
      modules: ["sgdisk"],
      output: "arm64",
      packaging: .Qemu,
      model: null,
      memory: 2048,
      screen: Screen(width: 720, height: 1280),
    ),
    Target(
      name: "virtual-arm64-webview",
      arch: .Arm64,
      product: "jfltespr_virt_arm64_webview",
      device: "virt_arm64_webview",
      kernel: "virt-arm64",
      patches: ["build", "mainline", "product", "lean"],
      modules: ["sgdisk"],
      output: "arm64",
      packaging: .Qemu,
      model: null,
      memory: 2048,
      screen: Screen(width: 720, height: 1280),
    ),
    Target(
      name: "jfltespr",
      arch: .Arm,
      product: "jfltespr_phone",
      device: "jfltespr",
      kernel: "jfltespr",
      patches: ["build", "mainline", "product", "armv7", "lean"],
      modules: [],
      output: "armv7",
      packaging: .BootImage,
      model: "SPH-L720",
      memory: 2048,
      screen: Screen(width: 1080, height: 1920),
    ),
    Target(
      name: "whyred",
      arch: .Arm64,
      product: "whyred_phone",
      device: "whyred",
      kernel: "whyred",
      patches: ["build", "mainline", "product", "lean"],
      modules: [],
      output: "arm64",
      packaging: .BootImage,
      model: "whyred",
      memory: 3072,
      screen: Screen(width: 1080, height: 2160),
    ),
    Target(
      name: "whyred-webview",
      arch: .Arm64,
      product: "whyred_phone_webview",
      device: "whyred_webview",
      kernel: "whyred",
      patches: ["build", "mainline", "product", "lean"],
      modules: [],
      output: "arm64",
      packaging: .BootImage,
      model: "whyred",
      memory: 3072,
      screen: Screen(width: 1080, height: 2160),
    ),
    Target(
      name: "whyred-mesa",
      arch: .Arm64,
      product: "whyred_phone_mesa",
      device: "whyred_mesa",
      kernel: "whyred",
      patches: ["build", "mainline", "product", "lean"],
      modules: [],
      output: "arm64",
      packaging: .BootImage,
      model: "whyred",
      memory: 3072,
      screen: Screen(width: 1080, height: 2160),
    ),
  ]
}

## The names of every target, for messages.
export pure names() -> Str {
  [target.name for target in all()].join(", ")
}

## Ends the name of a target built with debug information, and that of its output directory: such a build shares no compiled file with a normal one.
export const SYMBOLS = "-symbols"

## The target called NAME. Every target has a second one, NAME-symbols, which keeps the debug information.
export pure find(name: Str) -> Target? {
  for target in all() {
    return target when target.name == name
    return {...target, name: name, output: f"{target.output}{SYMBOLS}", patches: [patch for patch in target.patches if patch != "lean"]} when f"{target.name}{SYMBOLS}" == name
  }
  null
}

## The kernel built for BOARD.
export pure kernel(board: Str) -> Kernel? {
  for entry in kernels() { return entry when entry.board == board }
  null
}

## The kernel TARGET runs on under QEMU: its own, or for a real phone the virtual one of the same processor.
export pure virtual_kernel(target: Target) -> Kernel? {
  match target.packaging {
    Emulator => null
    Qemu => kernel(target.kernel ?? "")
    BootImage => kernel(if target.arch == .Arm { "virt" } else { "virt-arm64" })
  }
}

## Where the kernel build of KERNEL, whose output is in OUT, leaves its images.
export pure boot_directory(kernel: Kernel, out: Path) -> Path {
  fp"{out}/arch/{kernel.arch}/boot"
}
