##! Read-only questions about a built Android target: what an output needs, why it would rebuild, where time went, what failed.

use host
use registry

const USAGE = "usage: graph.xsh query TARGET OUTPUT | why TARGET GOAL | cost TARGET | artifact TARGET OUTPUT | failure TARGET"
const LONGEST = 20

type Action = {output: Str, milliseconds: Int}

type Share = {kind: Str, actions: Int, milliseconds: Int}

let root = host.repository()?
let lock = host.lock(root)?
let cache = host.cache()?

## Run the tree's own Ninja over TARGET's graph. Loading the graph takes about a gigabyte.
proc ninja(target: registry.Target, arguments: List[Str]) -> Result[Str, Error] {
  let box = host.Container(
    rootfs: fp"{cache}/rootfs",
    binds: [
      host.Bind(source: cache, path: "/work", writable: true),
      host.Bind(source: fp"{cache}/out/{target.output}", path: "/work/grapheneos/out", writable: true),
    ],
    environment: {PATH: "/usr/bin:/bin"},
    cwd: "/work/grapheneos",
    network: false,
  )
  let command = [
    "prebuilts/build-tools/linux-x86/bin/ninja",
    "-f",
    f"out/combined-{target.product}.ninja",
    @arguments,
  ]
  let log = fp"{cache}/logs/graph-{target.name}.log"
  host.logged(host.budgeted(host.admits(), "jf-graph", "3G", "10m", host.container_argv(box, command)), log)
  log.read_text()?
}

## The latest run of every output in Ninja's log. The log appends, so a later line replaces an earlier one.
proc actions(target: registry.Target) -> Result[List[Action], Error] {
  var latest: Map[Int] = {}
  for line in fp"{cache}/out/{target.output}/.ninja_log".read_lines()? {
    continue when line.starts_with("#")
    let fields = line.split("\t")
    continue when fields.len() < 5
    latest[fields[3]] = fields[1] as Int - fields[0] as Int
  }
  [{output: key, milliseconds: value} for {key, value} in latest]
}

pure kind(output: Str) -> Str {
  let name = output.split("/")[-1]
  let parts = name.split(".")
  if parts.len() < 2 { "(no extension)" } else { f".{parts[-1]}" }
}

proc cost(target: registry.Target) {
  let all = actions(target)?
  var shares: Map[Share] = {}
  for action in all {
    let name = kind(action.output)
    let old = shares.get(name) ?? Share(kind: name, actions: 0, milliseconds: 0)
    shares[name] = Share(kind: name, actions: old.actions + 1, milliseconds: old.milliseconds + action.milliseconds)
  }
  print f"{all.len()} actions; summed action time by kind of output:"
  let kinds = [value for {value} in shares] |> sort-by(desc: true) .milliseconds |> take(LONGEST)
  for share in kinds {
    print f"{share.milliseconds / 1000} s  {share.actions}  {share.kind}"
  }
  print "longest actions:"
  let slowest = all |> sort-by(desc: true) .milliseconds |> take(LONGEST)
  for action in slowest {
    print f"{action.milliseconds / 1000} s  {action.output}"
  }
}

proc failure(target: registry.Target) {
  let lines = fp"{cache}/logs/{target.name}.log".read_lines()?
  var from = -1
  for index in range(0, lines.len()) {
    from = index when lines[index].starts_with("FAILED:")
  }
  guard from >= 0 else {
    print "no failed action; the last log ends:"
    print lines[if lines.len() > 15 { lines.len() - 15 } else { 0 }..].join("\n")
    return
  }
  let end = if from + 40 < lines.len() { from + 40 } else { lines.len() }
  print lines[from..end].join("\n")
}

guard args.len() >= 2 else {
  eprint $USAGE
  exit 2
}

guard let target = registry.find(args[1]) else {
  eprint f"unknown target {args[1]}; one of {registry.names()}"
  exit 2
}

match [args[0], f"{args.len()}"] {
  ["query", "3"] => print ninja(target, ["-t", "query", args[2]])?
  ["why", "3"] => print ninja(target, ["-n", "-d", "explain", args[2]])?
  ["cost", "2"] => cost(target)
  ["failure", "2"] => failure(target)
  ["artifact", "3"] => {
    let file = fp"{cache}/out/{target.output}/{args[2]}"
    print f"{file.read_bytes()?.sha256().hex()}  {file}"
  }
  else => {
    eprint $USAGE
    exit 2
  }
}
