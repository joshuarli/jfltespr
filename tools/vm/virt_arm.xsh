##! Runs inside the VM image, which has no network: boots the packed ARMv7 phone under QEMU emulation, runs the checks over adb, and repeats cold boots. Fails when any check failed.

use android

let memory = args[0] as Int
let cores = args[1] as Int
let boots = args[2] as Int
let seconds = args[3] as Int
const place = p"/run/results"
const consoles = 20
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
  let deadline = begun + seconds * 1000000000
  while time.monotonic()? < deadline {
    let _ = android.host(device, ["disconnect", device.serial])?
    let _ = android.host(device, ["connect", device.serial])?
    return when android.shell(device, "echo attached") == "attached"
    time.sleep(2s)
  }
}

## Whether composed frames reached the display. Screenshots cannot show it: Android takes them before the composer hands a frame to the kernel.
proc check_display(boot: Int) {
  let lines = (run.capture --text grep -a " drmhwc " fp"{place}/logcat-{boot}.log").stdout.lines()
  let refused = lines |> where "Failed to create AtomicCommitArgs" in .
  android.report(device, "display", lines.len() > 0 and refused.len() == 0, f"{refused.len()} frames refused, {lines.len()} composer messages")
}

place.mkdir()
fp"{place}/checks.txt".write("")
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
check_display(1)
android.check_app_lifecycle(device)
android.records(device)
android.power_off(device, first)

for number in range(2, boots + 1) {
  let from = time.monotonic()?
  let guest = start(number)?
  attach(from)
  if android.booted(device, f"cold boot {number}", from, seconds, machine)? {
    android.check_launch(device, f"launch after boot {number}", 2, number)
  }
  android.power_off(device, guest)
}

exit 1 unless android.failures(device)? == 0
