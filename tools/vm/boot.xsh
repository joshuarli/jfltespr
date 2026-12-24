##! Runs inside the VM image: boots one guest and reports its `probe` lines, failing unless the probe passed and the guest powered off.

use vm

let kernel = fp"{args[0]}"
let initrd = fp"{args[1]}"
let memory = args[2] as Int
let limit = args[3] as Int
const console = p"/run/console.log"
let qemu = process.which("qemu-system-arm")?
let begun = time.monotonic()?
let deadline = begun + limit * 1000000000
let guest = vm.start(
  qemu,
  [
    "qemu-system-arm",
    "-machine",
    "virt-11.1,highmem=on",
    "-cpu",
    "cortex-a15",
    "-smp",
    "4",
    "-m",
    f"{memory}",
    "-nodefaults",
    "-display",
    "none",
    "-serial",
    "stdio",
    "-no-reboot",
    "-kernel",
    kernel.display(),
    "-initrd",
    initrd.display(),
    "-append",
    "console=ttyAMA0 rdinit=/init panic=-1",
  ],
  console,
  p"/run/qemu.log",
)?
defer vm.stop(guest)
let ready = vm.watch(guest, "probe-result PASS", ["probe-result FAIL", "Kernel panic"], begun, deadline)
let lines = console.read_lines()? |> where .starts_with("probe")

for line in lines { print line.trim() }

let seen = ready?
let status = if seen.exited != null { seen.exited } else { vm.wait_exit(guest, deadline)? }
exit 1 unless status.ok
print f"guest passed in {seen.elapsed_ms} ms and powered off"
