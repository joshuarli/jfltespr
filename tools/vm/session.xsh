##! Runs inside the VM image with internet access: starts the Arm phone with its screen, keyboard and pointer on a VNC socket, installs the Play packages it lacks, and leaves the phone to the person at the other end until they power it off.

use android
use phone

let arch = args[0].require(phone.Arch)?
let memory = args[1] as Int
let cores = args[2] as Int
const place = p"results"
# Google's packages, by the start of the directory their APK is in. Play services comes first because the store needs it.
let packages = [{name: "com.google.android.gms", directory: "gms"}, {name: "com.android.vending", directory: "vending"}]
let device = android.Device(adb: process.which("adb")?, serial: "127.0.0.1:5555", place:, patience: 10, server: "10.0.2.2")
let guest = phone.Phone(arch:, accelerator: .Tcg, locked: false, memory:, cores:, screen: phone.Screen(width: args[3] as Int, height: args[4] as Int), device:, seconds: 180)

place.mkdir()
fp"{place}/checks.txt".write("")
run rm -f vnc.sock
let begun = time.monotonic()?
let machine = phone.start(guest, 1, ["-vnc", "unix:vnc.sock"])?
defer machine.cancel()
phone.attach(guest, machine, begun)
exit 1 unless android.booted(device, "boot", begun, 180, f"{memory} MiB, {cores} vCPU")?
for {name, directory} in packages {
  let installed = android.shell(device, f"pm list packages {name}").lines()
  continue when f"package:{name}" in installed
  let newest = (run.text sh -c "ls -d /play/\"$1\"-* | sort -V | tail -n 1" newest $directory).trim()
  let parts = [entry.path.display() for entry in fs.children(fp"{newest}")? if entry.name.ends_with(".apk")]
  let outcome = android.host(device, ["install-multiple", @parts])?
  android.report(device, f"install {name}", "Success" in outcome, outcome)
}

# At this speed the phone's cursor moves exactly as far as the viewer's.
let _ = android.shell(device, "settings put system mouse_pointer_acceleration_enabled 0; settings put system pointer_speed -7")
# Any app on the phone could use its open adb port. This lasts until the next boot.
let _ = android.shell(device, "su 0 setprop ctl.stop adbd")
let probe = android.shell(device, "echo open")
android.report(device, "adb closed", "device offline" in probe or "not found" in probe, probe)

while process.wait_timeout([machine], timeout: 1h)? == null { print "still running" }
exit 1 unless android.failures(device)? == 0
