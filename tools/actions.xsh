##! Runs declared actions, skipping one whose command, inputs and outputs are unchanged.

use host

## One tool invocation: its argument vector, every file or directory it reads, and every file it writes.
export type Action = {name: Str, argv: List[Str], inputs: List[Path], outputs: List[Path]}

## Whether an action ran or was skipped.
export enum Outcome: Str { Ran = "ran", Current = "current" }

## What happened to one action, and why it ran.
export type Report = {name: Str, outcome: Outcome, reason: Str, millis: Int}

## What an action was run with and what it left behind.
export type Stamp = {command: Str, inputs: Map[Str], outputs: Map[Str]}

## The digest of every regular file under PATHS, keyed by path. A missing path is an error.
export proc digests(paths: List[Path]) [fs, error] -> Result[Map[Str], Error] {
  var found: Map[Str] = {}
  for path in paths {
    if path.is_dir() {
      for entry in fs.walk(path, gitignore: false, hidden: true)? {
        found[entry.path.display()] = hash.sha256(entry.path)?.hex() when entry.kind == "file"
      }
    } else {
      found[path.display()] = hash.sha256(path)?.hex()
    }
  }

  found
}

## Why an action must run again, or null when its stamp still describes the files on disk.
export pure stale(before: Stamp?, now: Stamp) -> Str? {
  return "never ran" when before == null
  return "command changed" when before.command != now.command
  for {key, value} in now.inputs {
    return f"input changed: {key}" when (before.inputs.get(key) ?? "") != value
  }

  for {key} in before.inputs {
    return f"input removed: {key}" when (now.inputs.get(key) ?? "") == ""
  }

  for {key, value} in before.outputs {
    return f"output changed: {key}" when (now.outputs.get(key) ?? "") != value
  }

  null
}

proc present(paths: List[Path]) -> Result[List[Path], Error] {
  [path for path in paths if path.exists()?]
}

## Run ACTION in CONTAINER unless its stamp in STATE is current. Outputs are deleted first, so a failed action leaves no stale file behind.
export proc perform(
  action: Action,
  container: host.Container,
  state: Path,
) [fs, process, time, error] -> Result[Report, Error] {
  let started = time.monotonic()?
  let stamp_path = fp"{state}/{action.name}.stamp.json"
  let command = json.encode(action.argv)?
  let inputs = digests(action.inputs)?
  let before = if stamp_path.exists() { json.read(stamp_path)?.require(Stamp)? } else { null }
  let now = Stamp(command:, inputs:, outputs: digests(present(action.outputs)?)?)
  let reason = stale(before, now)
  if reason == null {
    return Ok(Report(name: action.name, outcome: .Current, reason: "", millis: (time.monotonic()? - started) / 1000000))
  }

  stamp_path.remove()
  for output in action.outputs {
    output.remove()
    output.parent().mkdir()
  }

  host.logged(host.container_argv(container, action.argv), fp"{state}/{action.name}.log")
  let made = Stamp(command:, inputs:, outputs: digests(action.outputs)?)
  stamp_path.write_atomic(json.encode(made)?)
  Report(name: action.name, outcome: .Ran, reason:, millis: (time.monotonic()? - started) / 1000000)
}
