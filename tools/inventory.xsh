##! Reads what a connected phone says about itself, to answer the questions that only hardware can. It sends no command that changes the phone, and refuses a phone other than the target's.

use host
use identity
use registry

let cache = host.cache()?
const SECONDS = 20s

# What `fastboot getvar` may be asked. Every one is a question.
const BOOTLOADER = ["product", "variant", "unlocked", "secure", "version-bootloader", "version-baseband", "battery-voltage", "battery-soc-ok", "anti", "all"]

# Files and properties of the running system that the adb shell may read without root.
let system: Map[Str] = {
  build: "getprop ro.build.fingerprint; getprop ro.boot.hwversion; getprop ro.boot.hwc; getprop ro.boot.verifiedbootstate; getprop ro.boot.flash.locked",
  bootloader: "getprop ro.bootloader; getprop ro.boot.bootloader; getprop gsm.version.baseband",
  partitions: "ls -l /dev/block/bootdevice/by-name; ls -l /dev/block/platform/*/by-name; cat /proc/partitions",
  command_line: "cat /proc/cmdline",
  panel: "cat /sys/class/graphics/fb0/msm_fb_panel_info; getprop | grep -i panel",
  firmware: "ls -l /vendor/firmware/modem/image; ls -l /vendor/firmware; ls -l /system/etc/firmware; ls -l /system/etc/wifi",
  memory: "cat /proc/meminfo",
}

cli main(name: Str, mode = "system", serial = "") {
  guard let target = registry.find(name) else { fail f"unknown target {name}; one of {registry.names()}" }
  guard let model = target.model else { fail f"{name} is not a phone" }
  let choice = if serial == "" { [] } else { ["-s", serial] }
  let place = fp"{cache}/inventory/{name}"
  place.mkdir()
  match mode {
    "bootloader" => {
      let product = run.capture --text --timeout=SECONDS fastboot @choice getvar product
      identity.expect(model, identity.answer(product.stderr, "product"))?
      for question in BOOTLOADER {
        let reply = run.capture --text --timeout=SECONDS fastboot @choice getvar $question
        fp"{place}/bootloader-{question}.txt".write(identity.scrub(reply.stderr))
      }
    }
    "system" => {
      let names = run.text --timeout=SECONDS adb @choice shell "getprop ro.product.device; getprop ro.product.model"
      identity.expect(model, identity.calls_itself(names, model))?
      for {key: topic, value: command} in system {
        let reply = run.capture --text --timeout=SECONDS adb @choice shell $command
        fp"{place}/{topic}.txt".write(identity.scrub(reply.stdout))
      }
    }
    else => fail f"unknown mode {mode}; one of system, bootloader"
  }
  print f"wrote {place}; serial numbers are blanked"
}
