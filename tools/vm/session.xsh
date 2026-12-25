##! Runs inside the VM image with internet access: starts the ARMv7 phone with its screen, keyboard and pointer on a VNC socket, installs the Play packages it lacks, and leaves the phone to the person at the other end until they power it off.

use android
use phone

let memory = args[0] as Int
let cores = args[1] as Int
const place = p"/run/results"
# Google's packages, by the start of the directory their APK is in. Play services comes first because the store needs it.
let packages: Map[Str] = {"com.google.android.gms": "gms", "com.android.vending": "vending"}
let device = android.Device(adb: process.which("adb")?, serial: "127.0.0.1:5555", place:, patience: 10)
let guest = phone.Phone(memory:, cores:, device:, seconds: 180)

place.mkdir()
fp"{place}/checks.txt".write("")
run rm -f /run/vnc.sock
let begun = time.monotonic()?
let machine = phone.start(guest, 1, ["-vnc", "unix:/run/vnc.sock"])?
defer machine.cancel()
phone.attach(guest, begun)
exit 1 unless android.booted(device, "boot", begun, 180, f"{memory} MiB, {cores} vCPU")?
for {key: package, value: directory} in packages {
  let installed = android.shell(device, f"pm list packages {package}").lines()
  continue when f"package:{package}" in installed
  let newest = (run.text sh -c "ls -d /play/\"$1\"-*/base.apk | sort -V | tail -n 1" newest $directory).trim()
  let outcome = android.host(device, ["install", newest])?
  android.report(device, f"install {package}", "Success" in outcome, outcome)
}

while process.wait_timeout([machine], timeout: 1h)? == null { print "still running" }
exit 1 unless android.failures(device)? == 0
