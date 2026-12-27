##! Runs inside the VM image: boots one guest and reports its `probe` lines, failing unless the probe passed and the guest powered off.

use phone
use vm

let arch = args[0].require(phone.Arch)?
let kernel = fp"{args[1]}"
let initrd = fp"{args[2]}"
let memory = args[3] as Int
let limit = args[4] as Int
## The console line that means success.
let wanted = args[5]
const console = p"/run/console.log"
let qemu = process.which(phone.program(arch))?
let begun = time.monotonic()?
let deadline = begun + limit * 1000000000
let guest = vm.start(
  qemu,
  [
    phone.program(arch),
    "-machine",
    "virt-11.1,highmem=on",
    "-cpu",
    phone.processor(arch, .Tcg),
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
    "console=ttyAMA0 rdinit=/init panic=-1 report.once",
  ],
  console,
  p"/run/qemu.log",
)?
defer vm.stop(guest)
let ready = vm.watch(guest, wanted, ["probe-result FAIL", "Kernel panic"], begun, deadline)
let lines = [line for line in console.read_lines()? if line.starts_with("probe") or line.starts_with("report")]

for line in lines { print line.trim() }

let seen = ready?
let status = if seen.exited != null { seen.exited } else { vm.wait_exit(guest, deadline)? }
exit 1 unless status.ok
print f"guest passed in {seen.elapsed_ms} ms and powered off"
