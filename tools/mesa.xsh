##! Compiles Mesa's freedreno OpenGL ES driver for whyred's Adreno 512, apart from the images, which draw on the processor until the phone has been seen to work.

use host
use registry

const api = 36
let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let tree = fp"{cache}/grapheneos"
let sysroot = fp"{cache}/out/arm64/soong/ndk/sysroot"
let place = fp"{cache}/mesa"

if ! sysroot.exists()? {
  eprint f"{sysroot} is missing; build whyred first"
  exit 1
}
host.unpacked(lock.meson.url, lock.meson.sha256, fp"{cache}/meson")
run rm -rf -- $place
place.mkdir()
let box = host.Container(
  rootfs: fp"{cache}/rootfs",
  binds: [
    host.Bind(source: place, path: "/work", writable: true),
    host.Bind(source: root, path: "/repo", writable: false),
    host.Bind(source: fp"{cache}/meson", path: "/meson", writable: false),
    host.Bind(source: sysroot, path: "/sysroot", writable: false),
    host.Bind(source: fp"{tree}/external/mesa3d", path: "/mesa", writable: false),
    host.Bind(source: fp"{tree}/external/libdrm", path: "/libdrm", writable: false),
    host.Bind(source: fp"{tree}/prebuilts/clang/host/linux-x86/{lock.android.clang}", path: "/clang", writable: false),
  ],
  environment: {PATH: "/usr/bin:/bin", HOME: "/tmp", LANG: "C.UTF-8"},
  cwd: "/work",
  network: false,
)
host.logged(
  host.budgeted(host.admits(), "jf-mesa", "6G", "90m", host.container_argv(box, ["/bin/sh", "/repo/tools/mesa/build.sh", f"{api}"])),
  fp"{cache}/logs/mesa.log",
)
run cp fp"{root}/tools/mesa/Android.bp" fp"{place}/install/vendor/lib64/Android.bp"
print fp"{place}/libraries.txt".read_text()?.trim()
