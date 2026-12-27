##! Checks of a booted Android device over adb, the same for every virtual target. Each prints one `check` line and records it in the device's result directory.

const package = "dev.jfltespr.fixture"
const activity = "dev.jfltespr.fixture/.ProbeActivity"
const focused = "dumpsys window | grep mCurrentFocus="

## A device reached through ADB as SERIAL. Results go to PLACE. PATIENCE multiplies every time limit, for guests that run emulated. SERVER is the address at which the guest reaches this side's loopback.
export type Device = {adb: Path, serial: Str, place: Path, patience: Int, server: Str}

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

pure checks(device: Device) -> Path {
  fp"{device.place}/checks.txt"
}

## Print and record the outcome of the check NAME.
export proc report(device: Device, name: Str, passed: Bool, detail: Str) [fs, io, error] -> Result[Unit, Error] {
  let line = f"check {if passed { "PASS" } else { "FAIL" }} {name}: {detail.trim()}"
  let log = checks(device)
  run printf "%s\n" $line | run tee -a $log
}

## How many checks failed since the result directory was created.
export proc failures(device: Device) [fs, error] -> Result[Int, Error] {
  let lines = checks(device).read_lines()? |> where .starts_with("check FAIL")
  lines.len()
}

proc answer(device: Device, command: Str) [process, error] -> Result[Str, Error] {
  let {adb, serial} = device
  let limit = 120s * device.patience
  let reply = run.capture --text --timeout=limit $adb -s $serial shell $command
  guard reply.status.ok else { fail f"{reply.stdout.trim()} {reply.stderr.trim()}" }
  reply.stdout.trim()
}

## What COMMAND prints in the device's shell. A failure comes back as text that starts with `failed:`.
export proc shell(device: Device, command: Str) [process, error] -> Str {
  match answer(device, command) {
    Ok(text) => text
    Err(failure) => f"failed: {failure.message}"
  }
}

## What adb prints for ARGUMENTS, run on this side.
export proc host(device: Device, arguments: List[Str]) [process, error] -> Result[Str, Error] {
  let {adb, serial} = device
  let limit = 180s * device.patience
  let reply = run.capture --text --timeout=limit $adb -s $serial @arguments
  f"{reply.stdout.trim()} {reply.stderr.trim()}".trim()
}

## Poll COMMAND on the device until it succeeds and its output contains WANTED.
export proc appears(device: Device, command: Str, wanted: Str, seconds: Int) [process, time, error] -> Result[Bool, Error] {
  let deadline = time.monotonic()? + seconds * device.patience * 1000000000
  while time.monotonic()? < deadline {
    if let Ok(text) = answer(device, command) { return true when wanted in text }
    time.sleep(1s)
  }
  false
}

## Wait until the first user is unlocked, when apps can start. BEGUN is when the machine was started.
export proc booted(device: Device, name: Str, begun: Int, seconds: Int, machine: Str) -> Result[Bool, Error] {
  let done = appears(device, "getprop sys.boot_completed", "1", seconds)? and appears(device, "am get-started-user-state 0", "RUNNING_UNLOCKED", 60)?
  report(device, name, done, f"{(time.monotonic()? - begun) / 1000000} ms at {machine}")
  done
}

proc probe(device: Device) -> Result[Report?, Error] {
  let _ = shell(device, "logcat -c")
  let _ = shell(device, f"am force-stop {package}; am start -W -n {activity}")
  let read = "logcat -d -s -v raw jfltespr-probe:I"
  guard appears(device, read, "isolated_reads_app_file", 60)? else { return null }
  let lines = shell(device, read).lines() |> where .starts_with("{")
  json.decode(lines[lines.len() - 1])?.require(Report)?
}

## Launch the fixture app and check what it reports about itself and its sandbox.
export proc check_launch(device: Device, stage: Str, version: Int, launches: Int) -> Result[Unit, Error] {
  let seen = probe(device)?
  guard seen != null else {
    fp"{device.place}/unreported.txt".write(shell(device, "logcat -d"))
    report(device, stage, false, "the fixture app reported nothing")
    return
  }
  report(device, stage, seen.version == version and seen.launches == launches, f"version {seen.version}, launch {seen.launches}")
  report(
    device,
    f"{stage}, sandbox",
    ":untrusted_app" in seen.selinux_context and seen.isolated_uid != seen.uid and " open failed: E" in seen.isolated_reads_app_file,
    f"{seen.selinux_context}, isolated uid {seen.isolated_uid}, app file {seen.isolated_reads_app_file}",
  )
  fp"{device.place}/report-{version}.json".write(json.encode(seen)?)
}

proc fixture(version: Int) [env, error] -> Result[Str, Error] {
  Ok(f"{e"JFLTESPR_CACHE"?}/out/apk/fixture-app-{version}/fixture-app-{version}.apk")
}

proc install(device: Device, stage: Str, version: Int) {
  let text = host(device, ["install", "-r", fixture(version)?])?
  report(device, stage, "Success" in text, text)
}

# Whether ACTIVITY's window has the input focus. An activity can be resumed before that, or behind the lock screen.
proc in_front(device: Device, name: Str, activity: Str) {
  report(device, name, appears(device, focused, activity, 60)?, shell(device, focused))
}

## Security mode, memory, launcher, Settings, input, and, for a phone that is WIRED, an HTTP request to a server this starts on the host side.
export proc check_system(device: Device, memory: Int, wired: Bool) -> Result[Unit, Error] {
  let served = fp"{device.place}/served"
  served.mkdir()
  fp"{served}/token".write("jfltespr-network")
  let server = spawn run python3 -m http.server --bind 127.0.0.1 --directory $served 8000 ?
  defer server.cancel()
  let enforcing = shell(device, "getenforce")
  report(device, "selinux", enforcing == "Enforcing", enforcing)
  let total = shell(device, "awk '/^MemTotal/ {print \$2}' /proc/meminfo")
  report(device, "memory", total as Int <= memory * 1024, f"{total} KiB for {memory} MiB")
  let identity = shell(device, "getprop ro.build.fingerprint; getprop ro.build.version.release; getprop ro.product.cpu.abilist")
  report(device, "identity", ":userdebug/" in identity, identity)
  let _ = shell(device, "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
  in_front(device, "launcher", "QuickstepLauncher")
  let _ = shell(device, "am start -W -a android.settings.SETTINGS")
  in_front(device, "settings", "SettingsHomepageActivity")
  # Android ignores Home until it hears that the lock screen is gone, which can take seconds, so press it again like a person would.
  let home = appears(device, f"input keyevent KEYCODE_HOME; {focused}", "QuickstepLauncher", 60)?
  report(device, "input", home, shell(device, focused))
  if ! wired {
    print "check SKIP network: this phone's only network is Wi-Fi, which needs its hardware"
    return
  }

  let online = appears(device, "dumpsys connectivity", "CONNECTED extra", 60)?
  let reply = shell(device, f"printf 'GET /token HTTP/1.0\r\n\r\n' | nc -w 20 {device.server} 8000")
  report(device, "network", online and "jfltespr-network" in reply, reply)
}

## Install, update, refuse a downgrade, uninstall and reinstall the fixture app, launching it after each. It ends installed and launched once.
export proc check_app_lifecycle(device: Device) -> Result[Unit, Error] {
  install(device, "install", 1)
  check_launch(device, "first launch", 1, 1)
  check_launch(device, "second launch", 1, 2)
  install(device, "update", 2)
  check_launch(device, "launch after update", 2, 3)
  let refused = host(device, ["install", "-r", fixture(1)?])?
  report(device, "downgrade refused", "INSTALL_FAILED_VERSION_DOWNGRADE" in refused, "version 1 over version 2")
  let removed = host(device, ["uninstall", package])?
  report(device, "uninstall", "Success" in removed, removed)
  let _ = shell(device, "am wait-for-broadcast-idle --flush-broadcast-loopers")
  install(device, "reinstall", 2)
  check_launch(device, "launch after reinstall", 2, 1)
}

## Save what the device says about itself, and its screen.
export proc records(device: Device) -> Result[Unit, Error] {
  let commands: Map[Str] = {
    memory: "cat /proc/meminfo; dumpsys -t 60 meminfo",
    packages: "pm list packages -f",
    crashes: "logcat -d -b crash",
    log: "logcat -d",
    properties: "getprop",
  }
  for {key: name, value: command} in commands {
    fp"{device.place}/{name}.txt".write(shell(device, command))
  }
  let _ = shell(device, "screencap -p /data/local/tmp/screen.png")
  let _ = host(device, ["pull", "/data/local/tmp/screen.png", f"{device.place}/screen.png"])?
}

## Power Android off, and kill MACHINE when it has not exited after a minute.
export proc power_off(device: Device, machine: ProcessHandle) -> Result[Unit, Error] {
  let _ = shell(device, "sync; reboot -p")
  let _ = process.wait_timeout([machine], timeout: 60s * device.patience)?
  machine.cancel(signal: "TERM", kill_after: 5s)
}
