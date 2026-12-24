// PID 1 for guests whose userspace is Android's: Bionic needs /proc before any program can start.
#include <fcntl.h>
#include <stdio.h>
#include <sys/mount.h>
#include <unistd.h>

int main(void) {
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
    mount("tmpfs", "/tmp", "tmpfs", 0, NULL);
    int console = open("/dev/console", O_RDWR);
    for (int fd = 0; fd < 3; fd++) dup2(console, fd);
    execl("/system/bin/sh", "sh", "/probe.sh", (char *)NULL);
    perror("probe-result FAIL cannot start /system/bin/sh");
    return 1;
}
