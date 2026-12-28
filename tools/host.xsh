##! Where large inputs live and how a heavy command runs on this host.

type Donor = {url: Str, commit: Str}

type Android = {
  manifest: Str,
  tag: Str,
  commit: Str,
  signer_ed25519: Str,
  aosp_tag: Str,
  release_config: Str,
  clang: Str,
  build_number: Str,
  build_datetime: Str,
}

## The work of one phone community on the kernel: what changed between BASE, a release in the stable tree, and COMMIT.
export type Changes = {url: Str, commit: Str, base: Str}

## One pinned kernel source: COMMIT of the stable tree with the changes for a family of phones merged in, which gives TREE.
export type Kernel = {version: Str, url: Str, commit: Str, changes: Changes, tree: Str, build_timestamp: Str}

type Archive = {url: Str, sha256: Str}

## One pinned container image: its Dockerfile and local tag.
export type Image = {dockerfile: Str, tag: Str}

type Apps = {url: Str, key: Str}

type Images = {builder: Image, vm: Image}

## The pins in `sources.lock.json`.
export type Lock = {schema: Int, android: Android, kernels: Map[Kernel], graalvm: Archive, meson: Archive, platform_tools_mac: Archive, apps: Apps, images: Images, donors: Map[Donor]}

## The repository checkout that holds the running script, which sits directly under `tools/`.
export proc repository() [fs, process, error] -> Result[Path, Error] {
  process.script_path()?.resolve()?.parent().parent()
}

## Read and validate the source lock.
export proc lock(root: Path) [fs, error] -> Result[Lock, Error] {
  json.read(fp"{root}/sources.lock.json")?.require()?
}

## Sources, build outputs and logs are kept out of git here; `JFLTESPR_CACHE` overrides it.
export proc cache() [env, error] -> Result[Path, Error] {
  if let Ok(chosen) = e"JFLTESPR_CACHE" { return Ok(fp"{chosen}") }
  fp"{e"HOME"?}/.cache/jfltespr"
}

## Check out COMMIT of the git repository at URL as DEST. Does nothing when DEST is at COMMIT already, so changes made on top of it stay.
export proc checked_out(url: Str, commit: Str, dest: Path) [fs, process, error] -> Result[Unit, Error] {
  if dest.exists() {
    let head = run.text git -C $dest rev-parse HEAD
    return when head.trim() == commit
  }

  let partial = fp"{dest}.partial"
  run rm -rf -- $partial
  run git init --quiet $partial
  run git -C $partial fetch --quiet --depth=1 $url $commit
  run git -C $partial checkout --quiet --detach FETCH_HEAD
  run rm -rf -- $dest
  run mv $partial $dest
}

## Merge the changes of KERNEL into its stable release as DEST. Where both changed the same lines the release wins, and a patch in `patches/kernel` makes up for it. Does nothing when DEST holds the locked tree already, so changes made on top of it stay.
export proc merged(kernel: Kernel, dest: Path) [fs, process, error] -> Result[Unit, Error] {
  if dest.exists() {
    let held = run.text git -C $dest rev-parse "HEAD^{tree}"
    return when held.trim() == kernel.tree
  }

  let {commit, changes} = kernel
  let partial = fp"{dest}.partial"
  run rm -rf -- $partial
  run git init --quiet $partial
  run git -C $partial fetch --quiet --depth=1 ${kernel.url} $commit ${changes.base}
  run git -C $partial fetch --quiet --depth=1 ${changes.url} ${changes.commit}
  let merge = run.text git -C $partial merge-tree --write-tree --no-messages -X ours --merge-base=${changes.base} $commit ${changes.commit}
  let tree = merge.trim()
  guard tree == kernel.tree else { fail f"{changes.url} merged into {kernel.version} gives the tree {tree}, not the locked one" }
  let head = run.text git -C $partial -c user.name=jfltespr -c user.email=jfltespr commit-tree $tree -m ${kernel.version}
  run git -C $partial checkout --quiet --detach ${head.trim()}
  run rm -rf -- $dest
  run mv $partial $dest
}

## Download URL as DEST, which appears only once its SHA-256 is the locked one. Does nothing when DEST holds the locked file already.
export proc downloaded(url: Str, sha256: Str, dest: Path) [fs, process, error] -> Result[Unit, Error] {
  if dest.exists() {
    return when hash.sha256(dest)?.hex() == sha256
    dest.remove()
  }

  dest.parent().mkdir()
  let download = fp"{dest}.download"
  run curl --fail --location --proto =https --output $download $url
  let digest = hash.sha256(download)?.hex()
  if digest != sha256 {
    download.remove()
    fail f"{url} has SHA-256 {digest}, not the locked one"
  }

  run mv $download $dest
}

## Download the archive at URL, check its SHA-256, and unpack it without its top directory as DEST. Does nothing when DEST exists.
export proc unpacked(url: Str, sha256: Str, dest: Path) [fs, process, error] -> Result[Unit, Error] {
  return when dest.exists()
  let archive = fp"{dest}.archive"
  downloaded(url, sha256, archive)?
  let partial = fp"{dest}.partial"
  run rm -rf -- $partial
  partial.mkdir()
  run tar -x -f $archive -C $partial --strip-components=1
  run mv $partial $dest
}

## One directory shared into a container, at PATH inside it.
export type Bind = {source: Path, path: Str, writable: Bool}

## A container built from one of the pinned images: its root filesystem, what is shared into it, its environment, its working directory, and whether it can reach the network.
export type Container = {rootfs: Path, binds: List[Bind], environment: Map[Str], cwd: Str, network: Bool}

## The `bwrap` command line that runs COMMAND in CONTAINER without privileges.
export pure container_argv(container: Container, command: List[Str]) -> List[Str] {
  var argv = [
    "bwrap",
    "--die-with-parent",
    "--unshare-pid",
    "--unshare-ipc",
    "--unshare-uts",
    "--hostname",
    "builder",
    "--bind",
    container.rootfs.display(),
    "/",
    "--dev-bind",
    "/dev",
    "/dev",
    "--proc",
    "/proc",
    "--clearenv",
  ]
  argv += if container.network { ["--ro-bind", "/etc/resolv.conf", "/etc/resolv.conf"] } else { ["--unshare-net"] }
  for bind in container.binds { argv += [if bind.writable { "--bind" } else { "--ro-bind" }, bind.source.display(), bind.path] }
  for {key, value} in container.environment { argv += ["--setenv", key, value] }
  argv += ["--chdir", container.cwd, "--"]
  argv + command
}

## COMMAND inside a budgeted leaf named NAME when this host has `agent-admit`, else COMMAND itself.
export pure budgeted(admit: Bool, name: Str, memory: Str, patience: Str, command: List[Str]) -> List[Str] {
  return command unless admit
  ["agent-admit", "--class", "bench", "--name", name, "--memory-max", memory, "--wait", patience, "--", @command]
}

## Whether heavy commands on this host go through `agent-admit`.
export proc admits() [process] -> Bool {
  process.which("agent-admit") is Ok(_)
}

## A command that ran and failed, with the end of its log.
export error HostError = CommandFailed(log: Path, message: Str)

## Run ARGV with its output in LOG, and fail with the end of the log when it fails.
export proc logged(argv: List[Str], log: Path) [fs, process, error] -> Result[Unit, Error] {
  log.parent().mkdir()
  log.write("")
  let program = argv[0]
  let status = process.run(
    process.command_argv(program, argv, stdout: log, stderr: log, stdout_append: true, stderr_append: true),
  )?
  return when status.ok
  let lines = log.read_lines()?
  let from = if lines.len() > 30 { lines.len() - 30 } else { 0 }
  let ending = lines[from..].join("\n")
  Err(HostError.CommandFailed(log:, message: f"{program} failed; {log} ends:\n{ending}"))
}
