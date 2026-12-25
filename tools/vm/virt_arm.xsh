##! Runs inside the VM image, which has no network: boots the packed ARMv7 phone under QEMU emulation, runs the checks over adb, and repeats cold boots. Fails when any check failed.

use android

let memory = args[0] as Int
let cores = args[1] as Int
let boots = args[2] as Int
let seconds = args[3] as Int
const place = p"/run/results"
const consoles = 20
## QEMU's monitor. Pipes keep it out of the guest's reach, which a network port would not be.
const monitor = p"/tmp/monitor"
let qemu = process.which("qemu-system-arm")?
let device = android.Device(adb: process.which("adb")?, serial: "127.0.0.1:5555", place:, patience: 10)
let machine = f"{memory} MiB, {cores} vCPU, emulated Cortex-A15"

## Android's services open Cuttlefish's serial ports by number: 0 is the kernel's, 1 a shell, 2 the log. The rest lead nowhere.
pure console(number: Int, boot: Int) -> List[Str] {
  let backend = match number {
    1 => f"socket,id=console1,path=/run/console.sock,server=on,wait=off,logfile={place}/shell-{boot}.log"
    2 => f"file,id=console2,path={place}/logcat-{boot}.log"
    else => f"null,id=console{number}"
  }
  ["-chardev", backend, "-device", f"virtconsole,bus=ports.0,chardev=console{number}"]
}

proc start(boot: Int) -> Result[ProcessHandle, Error] {
  var ports: List[Str] = []
  for number in range(0, consoles) { ports += console(number, boot) }
  let arguments = [
    "qemu-system-arm",
    "-run-with",
    "exit-with-parent=on",
    "-machine",
    "virt-11.1,highmem=on",
    "-accel",
    "tcg,thread=multi,tb-size=1024",
    "-cpu",
    "cortex-a15",
    "-smp",
    f"{cores}",
    "-m",
    f"{memory}",
    "-nodefaults",
    "-no-reboot",
    "-display",
    "none",
    "-monitor",
    f"pipe:{monitor}",
    "-serial",
    f"file:{place}/kernel-{boot}.log",
    "-kernel",
    "/run/image/kernel",
    "-initrd",
    "/run/image/initrd.img",
    "-append",
    "console=ttyAMA0 bootconfig init=/init panic=-1 printk.devkmsg=on audit=1 loop.max_part=7 cma=0",
    "-drive",
    "if=none,id=system,file=/run/image/system.img,format=raw,read-only=on",
    "-device",
    "virtio-blk-pci-non-transitional,drive=system",
    "-drive",
    "if=none,id=data,file=/run/image/data.img,format=raw,discard=unmap",
    "-device",
    "virtio-blk-pci-non-transitional,drive=data",
    "-netdev",
    "user,id=net,hostfwd=tcp:127.0.0.1:5555-:5555",
    "-device",
    "virtio-net-pci-non-transitional,netdev=net",
    "-device",
    "virtio-gpu-pci,xres=720,yres=1280",
    "-device",
    "virtio-keyboard-pci",
    "-device",
    "virtio-tablet-pci",
    "-device",
    "virtio-rng-pci-non-transitional",
    "-device",
    "virtio-serial-pci-non-transitional,id=ports,max_ports=31",
    @ports,
  ]
  let log = fp"{place}/qemu-{boot}.log"
  spawn process.command_argv(qemu, arguments, stdout: log, stderr: fp"{log}.err")?
}

## Connect adb to the guest's network port, which answers late in boot and drops the connection at every power-off. BEGUN is when the guest was started.
proc attach(begun: Int) -> Result[Unit, Error] {
  let deadline = begun + seconds * device.patience * 1000000000
  while time.monotonic()? < deadline {
    let _ = android.host(device, ["disconnect", device.serial])?
    let _ = android.host(device, ["connect", device.serial])?
    return when android.shell(device, "echo attached") == "attached"
    time.sleep(2s)
  }
}

## The virtual display's picture, saved as NAME, and its number of colors. A blank display has one or two, and text has many.
proc picture(name: Str) -> Result[Int, Error] {
  let target = fp"{place}/{name}.ppm"
  run rm -f $target
  fp"{monitor}.in".write(f"screendump {target}\n")
  time.sleep(5s)
  (run.text sh -c "tail -c +17 \"$1\" | od -An -v -tx1 -w3 | sort -u | wc -l" colors $target).trim() as Int
}

## Whether the virtual display follows Android. An Android screenshot cannot tell: it is taken before the composer hands the frame to the kernel.
proc check_display() {
  let home = picture("display-home")?
  let _ = android.shell(device, "am start -W -a android.settings.SETTINGS")
  let settings = picture("display-settings")?
  let same = run.status cmp -s fp"{place}/display-home.ppm" fp"{place}/display-settings.ppm"
  android.report(device, "display", home >= 16 and settings >= 16 and ! same.ok, f"{home} colors at home, {settings} in Settings")
}

## Whether the running system has exactly the packages the repository lists, and none of the features and services the product excludes.
proc check_exclusions() {
  let packages = android.shell(device, "pm list packages | sort")
  fp"{place}/packages-found.txt".write(f"{packages}\n")
  let difference = run.capture --text diff /srv/device/virt_arm/packages.txt fp"{place}/packages-found.txt"
  android.report(device, "packages", difference.status.ok, if difference.status.ok { f"{packages.lines().len()} as listed" } else { difference.stdout })
  let features = android.shell(device, "pm list features").lines()
  let excluded = [line.split("\"")[1] for line in p"/srv/device/virt_arm/excluded_hardware.xml".read_lines()? if "<unavailable-feature" in line]
  let advertised = [name for name in excluded if f"feature:{name}" in features]
  android.report(device, "excluded features", advertised.is_empty() and excluded.len() > 0 and features.len() > 1, f"{advertised.len()} of {excluded.len()} advertised {advertised.join(" ")}")
  let processes = android.shell(device, "ps -A -o NAME").lines()
  let forbidden = ["bluetooth", "camera", "com.android.phone", "gnss", "nfc", "radio", "rild", "uwb"]
  let running = [name for name in processes if [word for word in forbidden if word in name.lower()].len() > 0]
  android.report(
    device,
    "excluded services",
    running.is_empty() and "system_server" in processes.join(" "),
    f"{running.len()} of {processes.len()} processes {running.join(" ")}",
  )
}

place.mkdir()
fp"{place}/checks.txt".write("")
run rm -f fp"{monitor}.in" fp"{monitor}.out"
run mkfifo fp"{monitor}.in" fp"{monitor}.out"
let begun = time.monotonic()?
let first = start(1)?
defer first.cancel()
attach(begun)
if ! android.booted(device, "first boot", begun, seconds, machine)? {
  android.records(device)
  exit 1
}

## The setup wizard and the lock screen would cover the launcher; a slow guest also locks between two checks.
let _ = android.shell(
  device,
  "svc power stayon true; locksettings set-disabled true; settings put global device_provisioned 1; settings put secure user_setup_complete 1; pm disable-user --user 0 app.grapheneos.setupwizard; input keyevent KEYCODE_HOME",
)
android.check_system(device, memory)
check_display()
check_exclusions()
android.check_app_lifecycle(device)
android.records(device)
android.power_off(device, first)

for number in range(2, boots + 1) {
  let from = time.monotonic()?
  let guest = start(number)?
  defer guest.cancel()
  attach(from)
  if android.booted(device, f"cold boot {number}", from, seconds, machine)? {
    android.check_launch(device, f"launch after boot {number}", 2, number)
  }
  android.power_off(device, guest)
}

exit 1 unless android.failures(device)? == 0
