##! Unpacks the pinned builder and VM images into root filesystems that `bwrap` can enter.

use host

let root = host.repository()?
let images = host.lock(root)?.images
let cache = host.cache()?

proc unpack(image: host.Image, name: Str) {
  let context = fp"{root}/{image.dockerfile}".parent()
  host.logged(["docker", "build", "-t", image.tag, context.display()], fp"{cache}/logs/image-{name}.log")
  let id = run.text docker image inspect --format "{{.Id}}" ${image.tag}
  let rootfs = fp"{cache}/{name}"
  let stamp = fp"{cache}/{name}.image-id"
  if rootfs.exists() and stamp.exists() and stamp.read_text()? == id {
    print f"{name}: current"
    return
  }

  let container = run.text docker create ${image.tag}
  let trimmed = container.trim()
  defer { run docker rm $trimmed }
  let archive_path = fp"{cache}/{name}.tar"
  run docker export -o $archive_path $trimmed
  run rm -rf -- $rootfs
  rootfs.mkdir()
  run tar -x --no-same-owner -f $archive_path -C $rootfs
  archive_path.remove()
  stamp.write_atomic(id)
  print f"{name}: unpacked {id.trim()}"
}

unpack(images.builder, "rootfs")
unpack(images.vm, "vmfs")
