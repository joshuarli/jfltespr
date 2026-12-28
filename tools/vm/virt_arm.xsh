##! Runs in the phone's directory, inside the VM image or on a Mac: boots the packed Arm phone under QEMU, runs the checks over adb, and repeats cold boots. Fails when any check failed.

use android
use phone

let arch = args[0].require(phone.Arch)?
let memory = args[1] as Int
let cores = args[2] as Int
let boots = args[3] as Int
let seconds = args[4] as Int
# The product's directory in `device/`, and whether it is made for a real phone.
let product = args[5]
let real = args[6] == "real"
let screen = phone.Screen(width: args[7] as Int, height: args[8] as Int)
const place = p"results"
let root = process.script_path()?.resolve()?.parent().parent().parent()
let accelerator = phone.accelerator(arch)?
let device = android.Device(
  adb: process.which("adb")?,
  serial: "127.0.0.1:5555",
  place:,
  patience: phone.patience(accelerator),
  server: phone.server(accelerator),
)
let guest = phone.Phone(arch:, accelerator:, locked: real, memory:, cores:, screen:, device:, seconds:)
let machine = f"{memory} MiB, {cores} vCPU, {accelerator} {phone.processor(arch, accelerator)}"

## The virtual display's picture, saved as NAME, and its number of colors. A blank display has one or two, and text has many.
proc picture(name: Str) -> Result[Int, Error] {
  let target = fp"{place}/{name}.ppm"
  run rm -f $target
  fp"{phone.monitor}.in".write(f"screendump {target}\n")
  time.sleep(5s)
  let count = "import sys; pixels = open(sys.argv[1], 'rb').read()[16:]; print(len({pixels[at:at + 3] for at in range(0, len(pixels), 3)}))"
  (run.text python3 -c $count $target).trim() as Int
}

## Whether the virtual display follows Android. An Android screenshot cannot tell: it is taken before the composer hands the frame to the kernel.
proc check_display() {
  # Any phone may be photographed before it has drawn: a slow one shows a home screen that is still black.
  var home = picture("display-home")?
  for _ in range(0, 12) {
    break when home >= 16
    home = picture("display-home")?
  }
  let _ = android.shell(device, "am start -W -a android.settings.SETTINGS")
  var settings = picture("display-settings")?
  for _ in range(0, 12) {
    break when settings >= 16 and ! (run.status cmp -s fp"{place}/display-home.ppm" fp"{place}/display-settings.ppm").ok
    settings = picture("display-settings")?
  }
  let same = run.status cmp -s fp"{place}/display-home.ppm" fp"{place}/display-settings.ppm"
  android.report(device, "display", home >= 16 and settings >= 16 and ! same.ok, f"{home} colors at home, {settings} in Settings")
}

## Whether the running system has exactly the packages the repository lists, and none of the features and services the product excludes.
proc check_exclusions() {
  let packages = android.shell(device, "pm list packages | sort")
  fp"{place}/packages-found.txt".write(f"{packages}\n")
  let listed = [
    line
    for directory in ["common", @if real { [] } else { ["virt"] }, product] if fp"{root}/device/{directory}/packages.txt".exists()?
    for line in fp"{root}/device/{directory}/packages.txt".read_lines()?
  ] |> sort
  fp"{place}/packages-listed.txt".write(f"{listed.join("\n")}\n")
  let difference = run.capture --text diff fp"{place}/packages-listed.txt" fp"{place}/packages-found.txt"
  android.report(device, "packages", difference.status.ok, if difference.status.ok { f"{packages.lines().len()} as listed" } else { difference.stdout })
  let features = android.shell(device, "pm list features").lines()
  let webview = "package:app.vanadium.webview" in listed
  let excluded = [
    line.split("\"")[1]
    for file in ["exclusions", @if webview { [] } else { ["no_webview"] }]
    for line in fp"{root}/device/common/{file}.xml".read_lines()? if "<unavailable-feature" in line
  ]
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

## Whether Android found the same SDK extensions as before. It works them out from the modules it finds, and apps read them to decide what they may call.
proc check_extensions() {
  let found = android.shell(device, "getprop | grep -F '[build.version.extensions.' | sort").lines()
  let listed = fp"{root}/device/common/extensions.txt".read_lines()?
  let changed = [f"+{line}" for line in found if line not in listed] + [f"-{line}" for line in listed if line not in found]
  android.report(device, "sdk extensions", changed.is_empty() and found.len() > 0, if changed.is_empty() { f"{found.len()} as listed" } else { changed.join(" ") })
}

## Whether the kernel holds GrapheneOS's restrictions for a system app. Android starts without them and only hides their switches.
proc check_restrictions() {
  # Every bit of `SELinuxFlags.ALL_RESTRICTIONS` but the one on executable memory, which every phone here lifts to draw in software.
  let wanted = "1fe"
  let flags = android.shell(device, "su 0 sh -c 'cat /proc/$(pidof com.android.systemui)/attr/grapheneos_flags'")
  android.report(device, "app restrictions", flags == wanted, flags)
}

# The parts of the screen that carry a label, as uiautomator describes them. While the screen changes there may be none.
proc labels() {
  let nodes = android.shell(device, "uiautomator dump /data/local/tmp/screen.xml > /dev/null 2>&1 && cat /data/local/tmp/screen.xml").split("<node ")
  [node for node in nodes if "text=\"" in node and "text=\"\"" not in node]
}

# Tap the middle of the first enabled part labelled LABEL, and say whether there was one.
proc tap(nodes: List[Str], label: Str) {
  let found = [node for node in nodes if f"text=\"{label}\"" in node and "enabled=\"true\"" in node]
  return false when found.is_empty()
  let corners = [part as Int for part in found[0].split("bounds=\"[")[1].split("]\"")[0].replace("][", with: ",").split(",")]
  let _ = android.shell(device, f"input tap {(corners[0] + corners[2]) / 2} {(corners[1] + corners[3]) / 2}")
  true
}

## Go through first-boot setup the way its owner would, skipping what can be skipped, and check the home screen it ends on.
proc check_setup() {
  let deadline = time.monotonic()? + 180 * device.patience * 1000000000
  var taps: List[Str] = []
  let state = "settings get global device_provisioned; settings get secure user_setup_complete"
  # The home screen can show for a moment between two pages, so only Android's own record says that setup is over.
  while time.monotonic()? < deadline and android.shell(device, state).lines() != ["1", "1"] {
    let _ = android.shell(device, "input keyevent KEYCODE_WAKEUP")
    let nodes = labels()?
    for label in ["Set up without Wi-Fi", "Skip anyway", "Skip", "Not now", "Next", "Start"] {
      if tap(nodes, label)? {
        taps += [label]
        break
      }
    }
    time.sleep(5s)
  }
  let finished = android.shell(device, state).lines()
  android.report(device, "first-boot setup", finished == ["1", "1"], f"tapped {taps.join(", ")}")
  # A slow guest locks before the home screen can be read, and again between two checks.
  let _ = android.shell(device, "svc power stayon true; locksettings set-disabled true; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard")
  let home = android.appears(device, "uiautomator dump /data/local/tmp/screen.xml > /dev/null 2>&1; cat /data/local/tmp/screen.xml", "text=\"Settings\"", 60)?
  let icons = [node.split("text=\"")[1].split("\"")[0] for node in labels()?]
  android.report(device, "home screen", home and "Files" in icons, icons.join(", "))
}

place.mkdir()
fp"{place}/checks.txt".write("")
# Its server would outlive this run where no container ends it.
defer { let _ = android.host(device, ["kill-server"]) }
let begun = time.monotonic()?
let first = phone.start(guest, 1, [])?
defer first.cancel()
phone.attach(guest, first, begun)
if ! android.booted(device, "first boot", begun, seconds, machine)? {
  android.records(device)
  exit 1
}

check_setup()
android.check_system(device, memory, ! real)
check_display()
check_exclusions()
check_extensions()
check_restrictions()
android.check_app_lifecycle(device)
android.records(device)
android.power_off(device, first)

for number in range(2, boots + 1) {
  let from = time.monotonic()?
  let running = phone.start(guest, number, [])?
  defer running.cancel()
  phone.attach(guest, running, from)
  if android.booted(device, f"cold boot {number}", from, seconds, machine)? {
    android.check_launch(device, f"launch after boot {number}", 2, number)
  }
  android.power_off(device, running)
}

exit 1 unless android.failures(device)? == 0
