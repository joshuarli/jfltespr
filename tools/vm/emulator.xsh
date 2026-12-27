##! Runs inside the builder image, which has no network: boots the packed emulator product, runs the checks over adb, and repeats cold boots. Fails when any check failed.

use android

let memory = args[0] as Int
let cores = args[1] as Int
let boots = args[2] as Int
let seconds = args[3] as Int
const place = p"/run/results"
let emulator = process.which("emulator")?
let device = android.Device(adb: process.which("adb")?, serial: "emulator-5554", place:, patience: 1, server: "10.0.2.2")
let machine = f"{memory} MiB, {cores} vCPU"

proc start(wipe: Bool, log: Path) -> Result[ProcessHandle, Error] {
  let arguments = [
    "emulator",
    "-no-window",
    "-gpu",
    "swangle_indirect",
    "-no-snapshot",
    "-no-audio",
    "-no-boot-anim",
    "-no-metrics",
    "-feature",
    "-GLAsyncSwap",
    "-camera-back",
    "none",
    "-camera-front",
    "none",
    "-accel",
    "on",
    "-memory",
    f"{memory}",
    "-cores",
    f"{cores}",
    "-show-kernel",
    @if wipe { ["-wipe-data"] } else { [] },
    @if memory < 4096 { ["-qemu", "-append", f"mem={memory}M"] } else { [] },
  ]
  spawn process.command_argv(emulator, arguments, stdout: log, stderr: fp"{log}.err")?
}

place.mkdir()
fp"{place}/checks.txt".write("")
run python3 /srv/tools/vm/loopback.py ?
let begun = time.monotonic()?
let first = start(true, fp"{place}/boot-1.log")?
defer first.cancel()
if ! android.booted(device, "first boot", begun, seconds, machine)? {
  android.records(device)
  exit 1
}

android.check_system(device, memory, true)
android.check_app_lifecycle(device)
android.records(device)
android.power_off(device, first)

for number in range(2, boots + 1) {
  let from = time.monotonic()?
  let guest = start(false, fp"{place}/boot-{number}.log")?
  defer guest.cancel()
  if android.booted(device, f"cold boot {number}", from, seconds, machine)? {
    android.check_launch(device, f"launch after boot {number}", 2, number)
  }
  android.power_off(device, guest)
}

exit 1 unless android.failures(device)? == 0
