##! An Arm virtual phone under QEMU, started from `image` in the working directory.

use android

const consoles = 20
## QEMU's monitor. Pipes keep it out of the guest's reach, which a network port would not be. They are in the phone's own directory, because all containers share `/tmp`.
export const monitor = p"monitor"

## The guest's processor architecture, by the same names as in the target registry, which the VM image does not hold.
export enum Arch: Str { Arm = "arm", Arm64 = "arm64" }

## What executes the guest: Apple's hypervisor, or QEMU's own translation.
export enum Accelerator: Str { Hvf = "hvf", Tcg = "tcg" }

## The accelerator this host has for ARCH. No hypervisor here runs the 32-bit phone.
export proc accelerator(arch: Arch) [process, error] -> Result[Accelerator, Error] {
  let machine = (run.text uname -sm).trim()
  Ok(if arch == .Arm64 and machine == "Darwin arm64" { .Hvf } else { .Tcg })
}

## How much longer than on hardware everything may take.
export pure patience(accelerator: Accelerator) -> Int {
  if accelerator == .Hvf { 1 } else { 10 }
}

## The guest's screen in pixels, held upright.
export type Screen = {width: Int, height: Int}

## ACCELERATOR executes the guest. A LOCKED one runs a real phone's images, whose adb has to be opened over the serial console. The rest are the guest's memory in MiB, its vCPUs, its screen in pixels, how it is reached, and the seconds a boot may take before the device's patience multiplies them.
export type Phone = {arch: Arch, accelerator: Accelerator, locked: Bool, memory: Int, cores: Int, screen: Screen, device: android.Device, seconds: Int}

## The QEMU program for ARCH.
export pure program(arch: Arch) -> Str {
  if arch == .Arm64 { "qemu-system-aarch64" } else { "qemu-system-arm" }
}

## The processor the guest sees: the host's own under a hypervisor, else the one QEMU emulates for ARCH. The 64-bit one is the smaller core of whyred's SDM636.
export pure processor(arch: Arch, accelerator: Accelerator) -> Str {
  if accelerator == .Hvf { "host" } else if arch == .Arm64 { "cortex-a53" } else { "cortex-a15" }
}

# On a Mac no container cuts the guest off, so QEMU does, and passes on only the test server that android.xsh starts.
pure network(accelerator: Accelerator) -> Str {
  let isolation = if accelerator == .Hvf { ",restrict=on,guestfwd=tcp:10.0.2.100:8000-cmd:nc 127.0.0.1 8000" } else { "" }
  f"user,id=net,hostfwd=tcp:127.0.0.1:5555-:5555{isolation}"
}

## Where the guest finds the test server that listens on this side's loopback.
export pure server(accelerator: Accelerator) -> Str {
  if accelerator == .Hvf { "10.0.2.100" } else { "10.0.2.2" }
}

# Android's services open Cuttlefish's serial ports by number: 0 is the kernel's, 1 a shell, 2 the log. The rest lead nowhere.
pure console(place: Path, number: Int, boot: Int) -> List[Str] {
  let backend = match number {
    1 => f"socket,id=console1,path=console.sock,server=on,wait=off,logfile={place}/shell-{boot}.log"
    2 => f"file,id=console2,path={place}/logcat-{boot}.log"
    else => f"null,id=console{number}"
  }
  ["-chardev", backend, "-device", f"virtconsole,bus=ports.0,chardev=console{number}"]
}

## Start the phone with the QEMU arguments EXTRA. Its logs carry the number BOOT.
export proc start(phone: Phone, boot: Int, extra: List[Str]) [fs, process, error] -> Result[ProcessHandle, Error] {
  let {arch, accelerator, memory, cores, screen, device} = phone
  let place = device.place
  let qemu = process.which(program(arch))?
  run rm -f fp"{monitor}.in" fp"{monitor}.out" serial.sock
  run mkfifo fp"{monitor}.in" fp"{monitor}.out"
  var ports: List[Str] = []
  for number in range(0, consoles) { ports += console(place, number, boot) }
  let arguments = [
    program(arch),
    "-run-with",
    "exit-with-parent=on",
    "-machine",
    "virt-11.1,highmem=on",
    "-accel",
    if accelerator == .Hvf { "hvf" } else { "tcg,thread=multi,tb-size=1024" },
    "-cpu",
    processor(arch, accelerator),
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
    "-chardev",
    f"socket,id=serial,path=serial.sock,server=on,wait=off,logfile={place}/kernel-{boot}.log",
    "-serial",
    "chardev:serial",
    "-kernel",
    "image/kernel",
    "-initrd",
    "image/initrd.img",
    "-append",
    "console=ttyAMA0 bootconfig init=/init panic=-1 printk.devkmsg=on audit=1 loop.max_part=7 cma=0",
    "-drive",
    "if=none,id=system,file=image/system.img,format=raw,read-only=on",
    "-device",
    "virtio-blk-pci-non-transitional,drive=system",
    "-drive",
    "if=none,id=data,file=image/data.img,format=raw,discard=unmap",
    "-device",
    "virtio-blk-pci-non-transitional,drive=data",
    "-netdev",
    network(accelerator),
    "-device",
    "virtio-net-pci-non-transitional,netdev=net",
    "-device",
    f"virtio-gpu-pci,xres={screen.width},yres={screen.height}",
    "-device",
    "virtio-keyboard-pci",
    "-device",
    # Android takes clicks from a relative mouse, but only hovering from QEMU's tablet.
    "virtio-mouse-pci",
    "-device",
    "virtio-rng-pci-non-transitional",
    "-device",
    "virtio-serial-pci-non-transitional,id=ports,max_ports=31",
    @ports,
    @extra,
  ]
  let log = fp"{place}/qemu-{boot}.log"
  spawn process.command_argv(qemu, arguments, stdout: log, stderr: fp"{log}.err")?
}

## Connect adb to the guest's network port, which answers late in boot and drops the connection at every power-off. BEGUN is when the guest, MACHINE, was started. Gives up when it stops running.
export proc attach(phone: Phone, machine: ProcessHandle, begun: Int) -> Result[Unit, Error] {
  let {device, seconds} = phone
  let deadline = begun + seconds * device.patience * 1000000000
  if phone.locked {
    let key = fp"{e"HOME"?}/.android/adbkey"
    key.parent().mkdir()
    if ! key.exists()? { run ${device.adb} keygen $key }
    let script = process.script_path()?.resolve()?.parent() / "console.py"
    run python3 $script serial.sock fp"{key}.pub" f"{seconds * device.patience}"
  }
  while time.monotonic()? < deadline {
    let _ = android.host(device, ["disconnect", device.serial])?
    let _ = android.host(device, ["connect", device.serial])?
    return when android.shell(device, "echo attached") == "attached"
    guard process.wait_timeout([machine], timeout: 2s)? == null else { fail f"the guest stopped; see {device.place}/kernel-*.log" }
  }
}
