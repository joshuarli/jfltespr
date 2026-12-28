##! What the bootloader and the partition table of each phone accept, from its donors' board files. The build enforces some of it as well, but only checks of the finished images prove it.

use registry

## What draws the screen of a phone: its graphics processor through Mesa, or its processor through SwiftShader, which has to make memory executable in every app.
export enum Drawing {Mesa, SwiftShader}

## HEADER are lines that `unpack_bootimg` prints for a boot image the bootloader accepts. BOOT and PARTITIONS are sizes in bytes; when SHARED is set, all other images share one partition of that size.
## COMPATIBLE is the device tree's name, with PANEL standing for the display panel where PANELS lists some. HARDWARE is what `androidboot.hardware` says. IMAGES maps a partition to the built image it gets, and MISC is the partition mounted as /misc. DRAWING is what draws.
export type Layout = {
  header: List[Str],
  boot: Int,
  partitions: Map[Int],
  shared: Int?,
  compatible: Str,
  panels: List[Str],
  hardware: Str,
  images: Map[Str],
  misc: Str,
  drawing: Drawing,
}

# A file that may be put in the images, with where it came from.
type Packaged = {path: Str, use: Str, license: Str, url: Str, sha256: Str}

# A file that only the phone has, on its PARTITION where that is known.
type OnPhone = {path: Str, partition: Str?, use: Str}

## All firmware one board uses.
export type Firmware = {packaged: List[Packaged], on_the_phone: List[OnPhone]}

## The firmware of BOARD, a kernel's name in the registry, from its `firmware.json` below the repository ROOT. A board without that file uses none.
export proc firmware(root: Path, board: Str) [fs, error] -> Result[Firmware, Error] {
  let manifest = fp"{root}/device/{board}/firmware.json"
  if manifest.exists()? { json.read(manifest)?.require()? } else { Firmware(packaged: [], on_the_phone: []) }
}

pure whyred(drawing: Drawing) -> Layout {
  Layout(
    header: ["boot image header version: 0", "page size: 4096"],
    boot: 67108864,
    partitions: {system: 3221225472, vendor: 838860800},
    shared: null,
    compatible: "xiaomi,whyred-PANEL",
    panels: registry.WHYRED_PANELS,
    hardware: "whyred",
    images: {system: "system.img", vendor: "vendor.img"},
    misc: "misc",
    drawing:,
  )
}

## The layout of the phone TARGET, or nothing when it is not a phone.
export pure layout(target: Str) -> Layout? {
  match target.replace(registry.SYMBOLS, with: "") {
    "jfltespr" => Layout(
      header: [
        "boot image header version: 0",
        "page size: 2048",
        "kernel load address: 0x80208000",
        "ramdisk load address: 0x82200000",
        "kernel tags load address: 0x80200100",
      ],
      boot: 10485760,
      partitions: {},
      shared: 2889875456,
      compatible: "samsung,jfltespr",
      panels: [],
      hardware: "jfltespr",
      images: {system: "super.img"},
      misc: "fota",
      drawing: .SwiftShader,
    )
    "whyred" | "whyred-webview" => whyred(.SwiftShader)
    "whyred-mesa" => whyred(.Mesa)
    else => null
  }
}
