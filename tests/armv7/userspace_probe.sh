#!/system/bin/sh
# Exercises Android's ARMv7 linker, Bionic, shell and toybox.
export PATH=/system/bin
failures=0
check() {
    name=$1
    shift
    if "$@"; then echo "probe $name PASS"; else echo "probe $name FAIL"; failures=$((failures + 1)); fi
}
echo "probe-info shell=$KSH_VERSION machine=$(uname -m) release=$(uname -r)"
check machine-armv7l [ "$(uname -m)" = armv7l ]
check arithmetic-32bit [ "$((0x7fffffff + 1))" = -2147483648 ]
check android-linker grep -q /system/bin/linker /proc/self/maps
check bionic-mapped grep -q /system/lib/libc.so /proc/self/maps
check scudo-allocator grep -q 'scudo' /proc/self/maps
check boringssl-sha256 [ "$(echo -n abc | sha256sum | cut -c1-16)" = ba7816bf8f01cfea ]
check subshell-pipe [ "$(ls /system/lib | grep -c libc.so)" = 1 ]
check large-file dd if=/dev/zero of=/tmp/sparse bs=1 count=1 seek=5000000000
check root-id [ "$(id -u)" = 0 ]
if [ "$failures" = 0 ]; then echo "probe-result PASS failures=0"; else echo "probe-result FAIL failures=$failures"; fi
sync
echo o > /proc/sysrq-trigger
