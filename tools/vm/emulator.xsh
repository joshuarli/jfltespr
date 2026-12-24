##! Runs inside the builder image, which has no network: boots the packed emulator product, runs the checks over adb, and repeats cold boots. Prints one `check` line per check and fails when any failed.

let memory = args[0] as Int
let cores = args[1] as Int
let boots = args[2] as Int
let seconds = args[3] as Int
const serial = "emulator-5554"
const package = "dev.jfltespr.fixture"
const activity = "dev.jfltespr.fixture/.ProbeActivity"
const place = p"/run/results"
let adb = process.which("adb")?
let emulator = process.which("emulator")?
var failed = 0

type Report = {
  version: Int,
  launches: Int,
  sdk: Int,
  abis: List[Str],
  process_64_bit: Bool,
  uid: Int,
  selinux_context: Str,
  debuggable: Bool,
  webview_provider: Str?,
  network_validated: Bool,
  features: List[Str],
  isolated_uid: Int,
  isolated_reads_app_file: Str,
}

proc report(name: Str, passed: Bool, detail: Str) {
  print f"check {if passed { "PASS" } else { "FAIL" }} {name}: {detail.trim()}"
  failed += if passed { 0 } else { 1 }
}

proc device(command: Str) -> Result[Str, Error] {
  let reply = run.capture --text --timeout=120s $adb -s $serial shell $command
  if reply.status.ok { reply.stdout.trim() } else { f"failed: {reply.stdout.trim()} {reply.stderr.trim()}" }
}

proc host_adb(arguments: List[Str]) -> Result[Str, Error] {
  let reply = run.capture --text --timeout=180s $adb -s $serial @arguments
  f"{reply.stdout.trim()} {reply.stderr.trim()}".trim()
}

## Poll COMMAND on the device until its output contains WANTED.
proc appears(command: Str, wanted: Str, limit: Int) -> Result[Bool, Error] {
  let deadline = time.monotonic()? + limit * 1000000000
  while time.monotonic()? < deadline {
    if let Ok(text) = device(command) { return true when wanted in text }
    time.sleep(1s)
  }
  false
}

proc start(wipe: Bool, log: Path) -> Result[ProcessHandle, Error] {
  let arguments = [
    "emulator",
    "-no-window",
    "-gpu",
    "swangle_indirect",
    "-no-snapshot",
    "-no-audio",
    "-no-boot-anim",
    "-no-metrics",
    "-feature",
    "-GLAsyncSwap",
    "-camera-back",
    "none",
    "-camera-front",
    "none",
    "-accel",
    "on",
    "-memory",
    f"{memory}",
    "-cores",
    f"{cores}",
    "-show-kernel",
    @if wipe { ["-wipe-data"] } else { [] },
    @if memory < 4096 { ["-qemu", "-append", f"mem={memory}M"] } else { [] },
  ]
  spawn process.command_argv(emulator, arguments, stdout: log, stderr: fp"{log}.err")?
}

## Power Android off, and kill the emulator when it has not exited after a minute.
proc stop(guest: ProcessHandle) {
  let _ = device("reboot -p")?
  let _ = process.wait_timeout([guest], timeout: 60s)?
  guest.cancel(signal: "TERM", kill_after: 5s)
}

proc booted(name: Str, begun: Int) -> Result[Bool, Error] {
  let done = appears("getprop sys.boot_completed", "1", seconds)? and appears("am get-started-user-state 0", "RUNNING_UNLOCKED", 60)?
  report(name, done, f"{(time.monotonic()? - begun) / 1000000} ms at {memory} MiB, {cores} vCPU")
  done
}

proc probe() -> Result[Report?, Error] {
  let _ = device("logcat -c")?
  let _ = device(f"am force-stop {package}; am start -W -n {activity}")?
  guard appears("logcat -d -s -v raw jfltespr-probe:I", "isolated_reads_app_file", 60)? else { return null }
  let text = device("logcat -d -s -v raw jfltespr-probe:I")?
  let lines = text.lines() |> where .starts_with("{")
  json.decode(lines[lines.len() - 1])?.require(Report)?
}

proc check_report(stage: Str, version: Int, launches: Int) {
  let seen = probe()?
  guard seen != null else {
    fp"{place}/unreported.txt".write(device("logcat -d")?)
    report(stage, false, "the fixture app reported nothing")
    return
  }
  report(stage, seen.version == version and seen.launches == launches, f"version {seen.version}, launch {seen.launches}")
  report(
    f"{stage}, sandbox",
    ":untrusted_app" in seen.selinux_context and seen.isolated_uid != seen.uid and seen.isolated_reads_app_file == "denied",
    f"{seen.selinux_context}, isolated uid {seen.isolated_uid}, app file {seen.isolated_reads_app_file}",
  )
  fp"{place}/report-{version}.json".write(json.encode(seen)?)
}

proc install(stage: Str, version: Int) {
  let text = host_adb(["install", "-r", f"/work/out/apk/fixture-app-{version}/fixture-app-{version}.apk"])?
  report(stage, "Success" in text, text)
}

proc records() {
  let commands: Map[Str] = {
    memory: "cat /proc/meminfo; dumpsys -t 60 meminfo",
    packages: "pm list packages -f",
    crashes: "logcat -d -b crash",
    log: "logcat -d",
    properties: "getprop",
  }
  for {key: name, value: command} in commands {
    fp"{place}/{name}.txt".write(device(command)?)
  }
}

place.mkdir()
run python3 /srv/tools/vm/loopback.py ?
let served = fp"{place}/served"
served.mkdir()
fp"{served}/token".write("jfltespr-network")
let server = spawn run python3 -m http.server --bind 127.0.0.1 --directory $served 8000 ?
defer server.cancel()
let begun = time.monotonic()?
let first = start(true, fp"{place}/boot-1.log")?
defer first.cancel()
if ! booted("first boot", begun)? {
  records()
  exit 1
}

let enforcing = device("getenforce")?
report("selinux", enforcing == "Enforcing", enforcing)
let total = device("awk '/^MemTotal/ {print \$2}' /proc/meminfo")?
report("memory", total as Int <= memory * 1024, f"{total} KiB for {memory} MiB")
report("identity", true, device("getprop ro.build.fingerprint; getprop ro.build.version.release; getprop ro.product.cpu.abilist")?)
report("launcher", appears("dumpsys activity activities | grep topResumedActivity=", "QuickstepLauncher", 60)?, device("dumpsys activity activities | grep topResumedActivity=")?)
let _ = device("input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; am start -W -a android.settings.SETTINGS")?
report("settings", appears("dumpsys activity activities | grep topResumedActivity=", "com.android.settings", 30)?, device("dumpsys activity activities | grep topResumedActivity=")?)
let _ = device("input keyevent KEYCODE_HOME")?
report("input", appears("dumpsys activity activities | grep topResumedActivity=", "QuickstepLauncher", 30)?, device("dumpsys activity activities | grep topResumedActivity=")?)
let online = appears("dumpsys connectivity", "CONNECTED extra", 60)?
let reply = device("printf 'GET /token HTTP/1.0\\r\\n\\r\\n' | nc -w 20 10.0.2.2 8000")?
report("network", online and "jfltespr-network" in reply, reply)

install("install", 1)
check_report("first launch", 1, 1)
check_report("second launch", 1, 2)
install("update", 2)
check_report("launch after update", 2, 3)
report("downgrade refused", "INSTALL_FAILED_VERSION_DOWNGRADE" in host_adb(["install", "-r", "/work/out/apk/fixture-app-1/fixture-app-1.apk"])?, "version 1 over version 2")
let removed = host_adb(["uninstall", package])?
report("uninstall", "Success" in removed, removed)
let _ = device("am wait-for-broadcast-idle --flush-broadcast-loopers")?
install("reinstall", 2)
check_report("launch after reinstall", 2, 1)
let _ = device("screencap -p /data/local/tmp/screen.png")?
let _ = host_adb(["pull", "/data/local/tmp/screen.png", f"{place}/screen.png"])?
records()
let _ = device("sync")?
stop(first)

for number in range(2, boots + 1) {
  let from = time.monotonic()?
  let guest = start(false, fp"{place}/boot-{number}.log")?
  let up = booted(f"cold boot {number}", from)?
  if up { check_report(f"launch after boot {number}", 2, number) }
  let _ = device("sync")?
  stop(guest)
}

exit 1 unless failed == 0
