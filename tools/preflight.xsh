##! Reports whether this host can run the hardware-free lanes, as one JSON receipt. No phone is needed or contacted.

use host

type Check = {name: Str, ok: Bool, detail: Str}

const GIB = 1073741824
const REQUIRED_TOOLS = ["bwrap", "curl", "docker", "git", "tar"]

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?

proc tool(name: Str) -> Check {
  if let Ok(found) = process.which(name) {
    Check(name: f"tool {name}", ok: true, detail: found.display())
  } else {
    Check(name: f"tool {name}", ok: false, detail: "not on PATH")
  }
}

proc present(name: Str, path: Path, remedy: Str) -> Check {
  let ok = path.exists() ?? false
  Check(name:, ok:, detail: if ok { path.display() } else { remedy })
}

cache.mkdir()
let memory = linux.meminfo()?
let free = linux.disk_usage(cache)?.collect()[0].available
var checks = [tool(name) for name in REQUIRED_TOOLS]
checks += [
  Check(
    name: "memory",
    ok: memory.total >= 16 * GIB,
    detail: f"{memory.total / GIB} GiB; an Android build needs an 8 GiB budget",
  ),
  Check(
    name: "disk",
    ok: free >= 200 * GIB,
    detail: f"{free / GIB} GiB free; sources take 155 GiB and one build output about 150 GiB",
  ),
  present("kvm", p"/dev/kvm", "no /dev/kvm: the x86_64 emulator would be too slow"),
  present("images", fp"{cache}/rootfs", "run the images task"),
  present("sources", fp"{cache}/grapheneos/build/soong/soong_ui.bash", "run the sync task"),
]
let failed = [check.name for check in checks if ! check.ok]
let receipt = {
  android: {tag: lock.android.tag, commit: lock.android.commit},
  kernels: [f"{name} {kernel.version}" for {key: name, value: kernel} in lock.kernels],
  cpus: cpu.count(),
  budgeted: host.admits(),
  checks: checks,
  ready: failed.is_empty(),
  physical_device: "not checked",
}
print (json.encode(receipt)?)
exit 1 unless receipt.ready
