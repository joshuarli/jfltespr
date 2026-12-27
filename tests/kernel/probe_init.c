#include <errno.h>
#include <fcntl.h>
#include <linux/android/binder.h>
#include <linux/bpf.h>
#include <linux/magic.h>
#include <linux/memfd.h>
#include <linux/reboot.h>
#include <linux/seccomp.h>
#include <linux/userfaultfd.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/prctl.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <sys/vfs.h>
#include <unistd.h>

static int failures;

static void check(const char *name, int ok) {
    printf("probe %s %s errno=%d\n", name, ok ? "PASS" : "FAIL", ok ? 0 : errno);
    failures += !ok;
}

static int mounted(const char *type, const char *path, unsigned long magic) {
    struct statfs st;
    mkdir(path, 0755);
    if (mount(type, path, type, 0, NULL) != 0 && errno != EBUSY) return 0;
    return statfs(path, &st) == 0 && (unsigned long)(uint32_t)st.f_type == magic;
}

static int binder_protocol(const char *path) {
    struct binder_version version = {0};
    int fd = open(path, O_RDWR | O_CLOEXEC);
    if (fd < 0) return -1;
    int rc = ioctl(fd, BINDER_VERSION, &version);
    close(fd);
    return rc == 0 ? (int)version.protocol_version : -1;
}

static int userfaultfd_minor_api(void) {
    struct uffdio_api api = {.api = UFFD_API, .features = 0};
    int fd = (int)syscall(__NR_userfaultfd, O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return 0;
    int rc = ioctl(fd, UFFDIO_API, &api);
    close(fd);
    return rc == 0;
}

static int bpf_array_map(void) {
    union bpf_attr attr;
    memset(&attr, 0, sizeof(attr));
    attr.map_type = BPF_MAP_TYPE_ARRAY;
    attr.key_size = 4;
    attr.value_size = 8;
    attr.max_entries = 1;
    int fd = (int)syscall(__NR_bpf, BPF_MAP_CREATE, &attr, sizeof(attr));
    if (fd < 0) return 0;
    close(fd);
    return 1;
}

int main(void) {
    struct utsname uts;
    setvbuf(stdout, NULL, _IONBF, 0);
    uname(&uts);
    printf("probe-info release=%s machine=%s pointer_bits=%zu long_bits=%zu time_bits=%zu\n", uts.release,
           uts.machine, sizeof(void *) * 8, sizeof(long) * 8, sizeof(time_t) * 8);
#ifdef __aarch64__
    check("kernel-arm64", strcmp(uts.machine, "aarch64") == 0);
    check("user-lp64", sizeof(void *) == 8 && sizeof(long) == 8);
#else
    check("kernel-armv7", strncmp(uts.machine, "armv7", 5) == 0);
    check("user-ilp32", sizeof(void *) == 4 && sizeof(long) == 4);
#endif
    check("proc", mounted("proc", "/proc", PROC_SUPER_MAGIC));
    check("sysfs", mounted("sysfs", "/sys", SYSFS_MAGIC));
    check("selinuxfs", mounted("selinuxfs", "/sys/fs/selinux", SELINUX_MAGIC));
    check("bpffs", mounted("bpf", "/sys/fs/bpf", BPF_FS_MAGIC));
    check("cgroup2", mounted("cgroup2", "/sys/fs/cgroup", CGROUP2_SUPER_MAGIC));
    check("tracefs", mounted("tracefs", "/sys/kernel/tracing", TRACEFS_MAGIC));
    check("binderfs", mounted("binder", "/binderfs", BINDERFS_SUPER_MAGIC));
    int protocol = binder_protocol("/binderfs/binder");
    printf("probe-info binder_protocol=%d expected=%d\n", protocol, BINDER_CURRENT_PROTOCOL_VERSION);
    check("binder-protocol", protocol == BINDER_CURRENT_PROTOCOL_VERSION);
    check("hwbinder", binder_protocol("/binderfs/hwbinder") == BINDER_CURRENT_PROTOCOL_VERSION);
    check("memfd-seal", syscall(__NR_memfd_create, "probe", MFD_CLOEXEC | MFD_ALLOW_SEALING) >= 0);
    check("userfaultfd", userfaultfd_minor_api());
    check("bpf-map", bpf_array_map());
    check("seccomp-filter", prctl(PR_GET_SECCOMP) == 0 &&
          syscall(__NR_seccomp, SECCOMP_GET_ACTION_AVAIL, 0, &(uint32_t){SECCOMP_RET_TRAP}) == 0);
    check("psi", access("/proc/pressure/memory", R_OK) == 0);
    check("pidfd", syscall(__NR_pidfd_open, getpid(), 0) >= 0);
    printf("probe-result %s failures=%d\n", failures ? "FAIL" : "PASS", failures);
    sync();
    syscall(__NR_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_POWER_OFF, NULL);
    return 1;
}
