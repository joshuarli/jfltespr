##! Which modules of the Android tree Soong gets to see.

## Hides modules from Soong: every directory in `directories`, and the first directory on a module's path named in `components`, except under `whole` or at a path in `keep`.
export type Scope = {directories: List[Str], components: List[Str], whole: List[Str], keep: List[Str]}

pure inside(path: Str, roots: List[Str]) -> Bool {
  roots |> any { |root| path == root or path.starts_with(f"{root}/") }
}

pure hidden_ancestor(blueprint: Str, scope: Scope) -> Str? {
  return null when inside(blueprint, scope.whole) or inside(blueprint, scope.directories)
  let parts = blueprint.split("/")
  var path = ""
  for part in parts[..parts.len() - 1] {
    path = if path == "" { part } else { f"{path}/{part}" }
    return null when path in scope.keep
    return path when part in scope.components
  }

  null
}

## The directories to hide, sorted, given the tree-relative path of every blueprint file.
export pure hidden(blueprints: List[Str], scope: Scope) -> List[Str] {
  var found: Map[Bool] = {directory: true for directory in scope.directories}
  for blueprint in blueprints {
    if let path = hidden_ancestor(blueprint, scope) { found[path] = true }
  }

  [key for {key} in found] |> sort
}
