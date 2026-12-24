##! Unpacks the pinned builder and VM images into root filesystems that `bwrap` can enter.

use host

let root = host.repository()?
let images = host.lock(root)?.images
let cache = host.cache()?

## The Dockerfile pins its base by digest and its packages by snapshot or version, so its own digest identifies the result.
proc unpack(image: host.Image, name: Str) {
  let dockerfile = fp"{root}/{image.dockerfile}"
  let identity = hash.sha256(dockerfile)?.hex()
  let rootfs = fp"{cache}/{name}"
  let stamp = fp"{cache}/{name}.dockerfile-sha256"
  if rootfs.exists() and stamp.exists() and stamp.read_text()? == identity {
    print f"{name}: current"
    return
  }

  stamp.remove()
  host.logged(
    ["docker", "build", "-t", image.tag, dockerfile.parent().display()],
    fp"{cache}/logs/image-{name}.log",
  )
  let container = run.text docker create ${image.tag}
  let trimmed = container.trim()
  defer { run docker rm $trimmed > /dev/null }
  let archive_path = fp"{cache}/{name}.tar"
  run docker export -o $archive_path $trimmed
  run rm -rf -- $rootfs
  rootfs.mkdir()
  run tar -x --no-same-owner -f $archive_path -C $rootfs
  archive_path.remove()
  stamp.write_atomic(identity)
  print f"{name}: unpacked"
}

unpack(images.builder, "rootfs")
unpack(images.vm, "vmfs")
