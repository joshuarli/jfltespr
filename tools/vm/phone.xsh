##! The ARMv7 virtual phone under QEMU emulation, started from `/run/image` inside the VM image.

use android

const consoles = 20
## QEMU's monitor. Pipes keep it out of the guest's reach, which a network port would not be. They are in the phone's own directory, because all containers share `/tmp`.
export const monitor = p"/run/monitor"

## The guest's memory in MiB, its vCPUs, how it is reached, and the seconds a boot may take before the device's patience multiplies them.
export type Phone = {memory: Int, cores: Int, device: android.Device, seconds: Int}

# Android's services open Cuttlefish's serial ports by number: 0 is the kernel's, 1 a shell, 2 the log. The rest lead nowhere.
pure console(place: Path, number: Int, boot: Int) -> List[Str] {
  let backend = match number {
    1 => f"socket,id=console1,path=/run/console.sock,server=on,wait=off,logfile={place}/shell-{boot}.log"
    2 => f"file,id=console2,path={place}/logcat-{boot}.log"
    else => f"null,id=console{number}"
  }
  ["-chardev", backend, "-device", f"virtconsole,bus=ports.0,chardev=console{number}"]
}

## Start the phone with the QEMU arguments EXTRA. Its logs carry the number BOOT.
export proc start(phone: Phone, boot: Int, extra: List[Str]) [fs, process, error] -> Result[ProcessHandle, Error] {
  let {memory, cores, device} = phone
  let place = device.place
  let qemu = process.which("qemu-system-arm")?
  run rm -f fp"{monitor}.in" fp"{monitor}.out"
  run mkfifo fp"{monitor}.in" fp"{monitor}.out"
  var ports: List[Str] = []
  for number in range(0, consoles) { ports += console(place, number, boot) }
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

## Connect adb to the guest's network port, which answers late in boot and drops the connection at every power-off. BEGUN is when the guest was started.
export proc attach(phone: Phone, begun: Int) -> Result[Unit, Error] {
  let {device, seconds} = phone
  let deadline = begun + seconds * device.patience * 1000000000
  while time.monotonic()? < deadline {
    let _ = android.host(device, ["disconnect", device.serial])?
    let _ = android.host(device, ["connect", device.serial])?
    return when android.shell(device, "echo attached") == "attached"
    time.sleep(2s)
  }
}
