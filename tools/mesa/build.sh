#!/bin/sh
# Cross-compiles Mesa's freedreno OpenGL ES driver for 64-bit ARM Android from copies of /mesa and /libdrm, with the tree's Clang and NDK sysroot.
# Usage: build.sh API_LEVEL, from an empty writable directory. Leaves the libraries in ./install.
set -eu
api=$1
target=aarch64-linux-android$api
cxx=/clang/android_libc++/ndk/aarch64
cp -R /mesa source
cp -R /libdrm source/subprojects/libdrm
printf '%s\n' '[wrap-file]' 'directory = libdrm' '' '[provide]' 'dependency_names = libdrm' > source/subprojects/libdrm.wrap

cat > cross.ini <<EOF
[binaries]
c = ['/clang/bin/clang', '--target=$target', '--sysroot=/sysroot']
cpp = ['/clang/bin/clang++', '--target=$target', '--sysroot=/sysroot', '-nostdinc++', '-isystem', '$cxx/include/c++/v1']
ar = '/clang/bin/llvm-ar'
strip = '/clang/bin/llvm-strip'
c_ld = 'lld'
cpp_ld = 'lld'
pkg-config = 'false'

[built-in options]
cpp_link_args = ['-nostdlib++', '-L$cxx/lib', '-lc++_static', '-lc++abi']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
EOF

meson setup build source --cross-file cross.ini --wrap-mode=nodownload --buildtype=release --prefix=/vendor --libdir=lib64 \
    -Dplatforms=android -Dplatform-sdk-version="$api" -Dandroid-stub=true -Dandroid-libbacktrace=disabled \
    -Dgallium-drivers=freedreno -Dvulkan-drivers= -Dfreedreno-kmds=msm -Dallow-fallback-for=libdrm \
    -Degl=enabled -Dgles1=disabled -Dgles2=enabled -Dopengl=false -Dgbm=disabled -Dglx=disabled \
    -Degl-lib-suffix=_mesa -Dgles-lib-suffix=_mesa -Dunversion-libgallium=true \
    -Dllvm=disabled -Dzstd=disabled -Dexpat=disabled -Dxmlconfig=disabled -Dbuild-tests=false
ninja -C build -j8
DESTDIR=$PWD/install meson install -C build --no-rebuild > /dev/null

# Only libraries Android gives to vendor processes, or built here, may be needed.
allowed=' libc.so libm.so libdl.so liblog.so libz.so libcutils.so libhardware.so libnativewindow.so libsync.so '
find install -type f -name '*.so' | sort > built
while read -r library; do allowed="$allowed$(basename "$library") "; done < built
while read -r library; do
    /clang/bin/llvm-readelf -d "$library" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' > needed
    while read -r name; do
        case $allowed in *" $name "*) ;; *) printf '%s needs %s\n' "$library" "$name" >&2; exit 1 ;; esac
    done < needed
    printf '%s %s needs %s\n' "$(sha256sum "$library" | cut -c1-64)" "${library#install}" "$(tr '\n' ' ' < needed)"
done < built > libraries.txt
grep -q libgallium_dri libraries.txt
