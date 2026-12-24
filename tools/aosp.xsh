##! The locked Android tree: signature-checked sync, and builds in a budgeted, network-less container.

use host
use scope

enum Target: Str { VirtualX86 = "virtual-x86_64", VirtualArm = "virtual-armv7" }

## The heap limit keeps Go tools from growing past the leaf, which would kill everything in it.
type Phase = {memory: Str, go_limit: Str, jobs: Int, high_memory_jobs: Int}

const ANALYSIS = Phase(memory: "17G", go_limit: "13GiB", jobs: 20, high_memory_jobs: 1)
const ACTIONS = Phase(memory: "10G", go_limit: "4GiB", jobs: 14, high_memory_jobs: 1)
const USAGE = "usage: aosp.xsh sync | build TARGET [GOAL...]"

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?
let tree = fp"{cache}/grapheneos"

pure product(target: Target) -> Str {
  match target {
    VirtualX86 => "sdk_phone64_x86_64"
    VirtualArm => "aosp_arm"
  }
}

proc container(network: Bool, environment: Map[Str], extra: List[host.Bind]) -> Result[host.Container, Error] {
  fp"{cache}/tmp".mkdir()
  var values: Map[Str] = {
    PATH: "/usr/sbin:/usr/bin:/sbin:/bin",
    HOME: "/work/home",
    LANG: "C.UTF-8",
    USER: "jfltespr",
    TMPDIR: "/tmp",
  }
  for {key, value} in environment { values[key] = value }
  host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [host.Bind(source: cache, path: "/work"), host.Bind(source: fp"{cache}/tmp", path: "/tmp"), @extra],
    environment: values,
    cwd: "/work/grapheneos",
    network:,
  )
}

proc inside(network: Bool, command: List[Str], log: Str) {
  let argv = host.container_argv(container(network, {}, [])?, command)
  host.logged(argv, fp"{cache}/logs/{log}.log")
}

## Fetch the manifest at the locked tag, check who signed it and that it is the locked commit, then fetch every project.
proc sync() {
  tree.mkdir()
  fp"{cache}/home".mkdir()
  fp"{cache}/keys".mkdir()
  fp"{cache}/keys/manifest_signers".write_atomic(fp"{root}/manifests/allowed_signers".read_text()?)
  let identity: Map[Str] = {"user.name": "jfltespr", "user.email": "builder@localhost", "color.ui": "false"}
  for {key, value} in identity {
    inside(false, ["git", "config", "--global", key, value], "sync")
  }

  let tag = lock.android.tag
  inside(
    true,
    [
      "repo",
      "init",
      "-u",
      lock.android.manifest,
      "-b",
      f"refs/tags/{tag}",
      "--depth=1",
      "--no-clone-bundle",
    ],
    "sync",
  )
  let manifests = "/work/grapheneos/.repo/manifests"
  inside(
    false,
    ["git", "-C", manifests, "-c", "gpg.ssh.allowedSignersFile=/work/keys/manifest_signers", "verify-tag", tag],
    "sync",
  )
  let have = run.text git -C ${fp"{tree}/.repo/manifests"} rev-parse HEAD
  guard have.trim() == lock.android.commit else {
    fail f"manifest {tag} is {have.trim()}, not the locked {lock.android.commit}"
  }

  let local = fp"{tree}/.repo/local_manifests"
  local.mkdir()
  fp"{local}/jfltespr.xml".write_atomic(fp"{root}/manifests/local.xml".read_text()?)
  inside(
    true,
    ["repo", "sync", "-c", "--no-tags", "--no-clone-bundle", "--optimized-fetch", "--prune", "-j8"],
    "sync",
  )
  print f"synced {tag}"
}

## Hide the modules `manifests/module-scope.json` selects from Soong's file finder. The whole graph needs more memory than this host can give one build; a hidden module that something needs fails the build as a missing dependency.
proc hide_modules() {
  let rules = json.read(fp"{root}/manifests/module-scope.json")?.require(scope.Scope)?
  let listing = run.text fd --no-ignore --type f --exclude out --base-directory $tree --strip-cwd-prefix=always \
    "^Android\\.(bp|mk)$"
  let wanted = scope.hidden(listing.lines(), rules)
  let applied = fp"{cache}/hidden-modules"
  if applied.exists() {
    for directory in applied.read_lines()? { fp"{tree}/{directory}/.find-ignore".remove() }
  }

  applied.write_atomic(wanted.join("\n"))
  for directory in wanted { fp"{tree}/{directory}/.find-ignore".write("") }
}

proc soong(target: Target, phase: Phase, goals: List[Str], log: Str) {
  let out = fp"{cache}/out/{target}"
  out.mkdir()
  fp"{tree}/out".mkdir()
  let environment: Map[Str] = {
    BUILD_DATETIME: lock.android.build_datetime,
    BUILD_NUMBER: lock.android.build_number,
    BUILD_USERNAME: "jfltespr",
    BUILD_HOSTNAME: "builder",
    GOMEMLIMIT: phase.go_limit,
    NINJA_HIGHMEM_NUM_JOBS: f"{phase.high_memory_jobs}",
    ALLOW_MISSING_DEPENDENCIES: "true",
    SOONG_INCREMENTAL_ANALYSIS: "false",
  }
  let box = container(false, environment, [host.Bind(source: out, path: "/work/grapheneos/out")])?
  let command = [
    "build/soong/soong_ui.bash",
    "--make-mode",
    f"TARGET_PRODUCT={product(target)}",
    f"TARGET_RELEASE={lock.android.release_config}",
    "TARGET_BUILD_VARIANT=userdebug",
    f"-j{phase.jobs}",
    @goals,
  ]
  let argv = host.budgeted(host.admits(), "jf-aosp", phase.memory, "90m", host.container_argv(box, command))
  host.logged(argv, fp"{cache}/logs/{log}.log")
}

proc build(target: Target, goals: List[Str]) {
  hide_modules()
  soong(target, ANALYSIS, ["nothing"], f"{target}-analysis")
  soong(target, ACTIONS, goals, f"{target}")
  print f"built {goals.join(" ")} for {target}"
}

if args.is_empty() {
  eprint $USAGE
  exit 2
}

if args[0] == "sync" and args.len() == 1 {
  sync()
  exit 0
}

if args[0] == "build" and args.len() > 1 {
  guard let target = args[1].require(Target) else {
    eprint f"unknown target {args[1]}; one of virtual-x86_64, virtual-armv7"
    exit 2
  }

  build(target, if args.len() > 2 { args[2..] } else { ["droid"] })
  exit 0
}

eprint $USAGE
exit 2
