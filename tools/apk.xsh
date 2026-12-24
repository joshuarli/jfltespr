##! Builds a signed APK from a source directory with the locked tree's SDK tools, without Gradle or Soong.
##
## Inputs are `AndroidManifest.xml`, `res/`, `java/` and optionally `aidl/`. The signing key is AOSP's public test key, so the result is a fixture, never a release.

use actions
use host

error ApkError = NoPackage(manifest: Path)

type Built = {apk: Str, sha256: Str, version: Int, actions: List[actions.Report]}

const PLATFORM = "37.2"
const TARGET_SDK = "36"
const MIN_SDK = "26"

let root = host.repository()?
let cache = host.cache()?
let tree = fp"{cache}/grapheneos"

let box = host.Container(
  rootfs: fp"{cache}/rootfs",
  binds: [host.Bind(source: cache, path: "/work"), host.Bind(source: root, path: "/repo")],
  environment: {PATH: "/usr/bin:/bin", HOME: "/tmp", LANG: "C.UTF-8"},
  cwd: "/work",
  network: false,
)

pure prebuilt(relative: Str) -> Path {
  fp"{tree}/prebuilts/{relative}"
}

# The container sees the cache at /work and this repository at /repo.
pure see(path: Path) -> Str {
  if path.starts_with(cache) { f"/work/{path.relative_to(cache)?}" } else { f"/repo/{path.relative_to(root)?}" }
}

proc sources(dir: Path, extension: Str) -> Result[List[Path], Error] {
  return Ok([]) unless dir.exists()
  let entries = fs.walk(dir, gitignore: false)? |> where .kind == "file" and .ext == extension
  let paths = [entry.path for entry in entries]
  paths |> sort-by .display()
}

proc package_name(manifest: Path) -> Result[Str, Error] {
  let declared = regex.compile("<manifest[^>]*\\spackage=\"([A-Za-z0-9_.]+)\"")?
  let found = declared.captures(manifest.read_text()?)
  return Err(ApkError.NoPackage(manifest)) when found.is_empty()
  found[1]
}

proc build(app: Path, version: Int, out: Path) -> Result[Built, Error] {
  let java = prebuilt("jdk/jdk21/linux-x86/bin/java")
  let jdk = prebuilt("jdk/jdk21/linux-x86/release")
  let platform = prebuilt(f"sdk/{PLATFORM}/public/android.jar")
  let r8 = prebuilt("r8/r8.jar")
  let aapt2 = prebuilt("sdk/tools/linux/bin/aapt2")
  let apksigner = prebuilt("sdk/tools/linux/lib/apksigner.jar")
  let aidl = prebuilt("sdk/tools/linux/bin/aidl")
  let soong_zip = prebuilt("build-tools/linux-x86/bin/soong_zip")
  let merge_zips = prebuilt("build-tools/linux-x86/bin/merge_zips")
  let zipalign = prebuilt("build-tools/linux-x86/bin/zipalign")
  let manifest = fp"{app}/AndroidManifest.xml"
  let resources = fp"{app}/res"
  let interfaces = fp"{app}/aidl"
  let state = fp"{out}/state"
  state.mkdir()

  let generated = fp"{out}/gen"
  var plan: List[actions.Action] = []
  var stubs = []
  for source in sources(interfaces, "aidl")? {
    let relative = source.relative_to(interfaces)?
    let stub = fp"{generated}/{relative.display().replace(".aidl", with: ".java")}"
    stubs += [stub]
    plan += [
      actions.Action(
        name: f"aidl-{relative.display().replace("/", with: ".")}",
        argv: [
          see(aidl),
          "--lang=java",
          f"-I{see(interfaces)}",
          "-o",
          see(generated),
          see(source),
        ],
        inputs: [
          interfaces,
          aidl,
        ],
        outputs: [
          stub,
        ],
      ),
    ]
  }

  let compiled = fp"{out}/res.zip"
  let linked = fp"{out}/linked.apk"
  let symbols = fp"{out}/r"
  let r_java = fp"{symbols}/{package_name(manifest)?.replace(".", with: "/")}/R.java"
  let java_sources = [@sources(fp"{app}/java", "java")?, @stubs, r_java]
  let source_names = [see(path) for path in java_sources]
  let classes = fp"{out}/classes.jar"
  let dex = fp"{out}/dex.zip"
  let merged = fp"{out}/merged.apk"
  let aligned = fp"{out}/aligned.apk"
  let signed = fp"{out}/{app.name()}-{version}.apk"
  let certificates = fp"{out}/certificates.txt"
  let key = fp"{tree}/build/make/target/product/security/testkey.pk8"
  let certificate = fp"{tree}/build/make/target/product/security/testkey.x509.pem"
  let hide_java = fp"{tree}/frameworks/libs/modules-utils/java/android/annotation/Hide.java"
  let compile_script = fp"{root}/tools/apk/javac_jar.sh"
  let verify_script = fp"{root}/tools/apk/verify.sh"
  plan += [
    actions.Action(
      name: "aapt2-compile",
      argv: [
        see(aapt2),
        "compile",
        "--dir",
        see(resources),
        "-o",
        see(compiled),
      ],
      inputs: [
        resources,
        aapt2,
      ],
      outputs: [
        compiled,
      ],
    ),
    actions.Action(
      name: "aapt2-link",
      argv: [
        see(aapt2),
        "link",
        "-I",
        see(platform),
        "--manifest",
        see(manifest),
        "--min-sdk-version",
        MIN_SDK,
        "--target-sdk-version",
        TARGET_SDK,
        "--version-code",
        f"{version}",
        "--version-name",
        f"{version}",
        "--java",
        see(symbols),
        "-o",
        see(linked),
        see(compiled),
      ],
      inputs: [
        compiled,
        manifest,
        platform,
        aapt2,
      ],
      outputs: [
        linked,
        r_java,
      ],
    ),
    actions.Action(
      name: "javac",
      argv: [
        "/bin/sh",
        see(compile_script),
        see(jdk.parent()),
        see(platform),
        see(hide_java),
        see(classes),
        see(soong_zip),
        @source_names,
      ],
      inputs: [
        @java_sources,
        platform,
        hide_java,
        compile_script,
        jdk,
        soong_zip,
      ],
      outputs: [
        classes,
      ],
    ),
    actions.Action(
      name: "d8",
      argv: [
        see(java),
        "-XX:+UseSerialGC",
        "-cp",
        see(r8),
        "com.android.tools.r8.D8",
        "--release",
        "--min-api",
        MIN_SDK,
        "--lib",
        see(platform),
        "--output",
        see(dex),
        see(classes),
      ],
      inputs: [
        classes,
        platform,
        r8,
        jdk,
      ],
      outputs: [
        dex,
      ],
    ),
    actions.Action(
      name: "package",
      argv: [
        see(merge_zips),
        "-s",
        see(merged),
        see(linked),
        see(dex),
      ],
      inputs: [
        linked,
        dex,
        merge_zips,
      ],
      outputs: [
        merged,
      ],
    ),
    actions.Action(
      name: "zipalign",
      argv: [
        see(zipalign),
        "-f",
        "-P",
        "16",
        "4",
        see(merged),
        see(aligned),
      ],
      inputs: [
        merged,
        zipalign,
      ],
      outputs: [
        aligned,
      ],
    ),
    actions.Action(
      name: "sign",
      argv: [
        see(java),
        "-XX:+UseSerialGC",
        "-jar",
        see(apksigner),
        "sign",
        "--key",
        see(key),
        "--cert",
        see(certificate),
        "--v4-signing-enabled",
        "false",
        "--out",
        see(signed),
        see(aligned),
      ],
      inputs: [
        aligned,
        apksigner,
        key,
        certificate,
        jdk,
      ],
      outputs: [
        signed,
      ],
    ),
    actions.Action(
      name: "verify",
      argv: [
        "/bin/sh",
        see(verify_script),
        see(java),
        see(apksigner),
        see(zipalign),
        MIN_SDK,
        see(signed),
        see(certificates),
      ],
      inputs: [
        signed,
        apksigner,
        verify_script,
        zipalign,
        jdk,
      ],
      outputs: [
        certificates,
      ],
    ),
  ]

  let reports = [actions.perform(action, box, state)? for action in plan]
  Built(apk: signed.display(), sha256: hash.sha256(signed)?.hex(), version:, actions: reports)
}

cli main(app: Path, version = 1, out = "") {
  let source = path.absolute(app)?
  let place = if out == "" { fp"{cache}/out/apk/{source.name()}-{version}" } else { path.absolute(fp"{out}")? }
  print (json.encode(build(source, version, place)?)?)
}
