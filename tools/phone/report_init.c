// The only program of a diagnostic boot image: reports what the kernel found on a phone. It opens no storage device and
// mounts nothing but the kernel's own file systems, so starting it with `fastboot boot` leaves the phone as it was.
// The report goes to the screen's console, and to a USB serial port each time the computer sends a line there.
#include <dirent.h>
#include <fcntl.h>
#include <linux/reboot.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/klog.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <termios.h>
#include <unistd.h>

static char buffer[1 << 20];

// Blanks what identifies this one phone, so that a report can be shared.
static void scrub(char *text) {
    static const char *const keys[] = {"serialno=", "SERIAL_NUMBER=", "cpuid=", "mac=", "uid=", "SerialNumber: "};
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
        for (char *at = strcasestr(text, keys[i]); at; at = strcasestr(at, keys[i])) {
            for (at += strlen(keys[i]); *at && *at != ' ' && *at != '\n'; at++) *at = 'x';
        }
    }
}

static int load(const char *path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    size_t used = 0;
    ssize_t got = 0;
    if (fd < 0) return 0;
    while (used < sizeof(buffer) - 1 && (got = read(fd, buffer + used, sizeof(buffer) - 1 - used)) > 0) used += (size_t)got;
    close(fd);
    // Device tree properties are lists of strings with a zero byte after each.
    for (size_t i = 0; i < used; i++) if (!buffer[i]) buffer[i] = ' ';
    while (used && (buffer[used - 1] == '\n' || buffer[used - 1] == ' ')) used--;
    buffer[used] = 0;
    scrub(buffer);
    return used > 0;
}

static void show(FILE *out, const char *title, const char *path) {
    if (load(path)) fprintf(out, "report %s: %s\n", title, buffer);
}

// Shows FILE of every entry of DIRECTORY.
static void each(FILE *out, const char *directory, const char *file) {
    char path[512];
    struct dirent *entry;
    DIR *listing = opendir(directory);
    if (!listing) return;
    while ((entry = readdir(listing))) {
        if (entry->d_name[0] == '.') continue;
        snprintf(path, sizeof(path), "%s/%s/%s", directory, entry->d_name, file);
        if (load(path)) fprintf(out, "report %s %s: %s\n", entry->d_name, file, buffer);
    }
    closedir(listing);
}

// Shows every file of DIRECTORY.
static void all(FILE *out, const char *directory) {
    char path[512];
    struct dirent *entry;
    DIR *listing = opendir(directory);
    if (!listing) return;
    while ((entry = readdir(listing))) {
        if (entry->d_name[0] == '.') continue;
        snprintf(path, sizeof(path), "%s/%s", directory, entry->d_name);
        show(out, entry->d_name, path);
    }
    closedir(listing);
}

static void report(FILE *out) {
    struct utsname uts;
    uname(&uts);
    fprintf(out, "report kernel: %s %s\n", uts.release, uts.machine);
    show(out, "command line", "/proc/cmdline");
    show(out, "model", "/proc/device-tree/model");
    show(out, "compatible", "/proc/device-tree/compatible");
    show(out, "memory", "/proc/meminfo");
    // Names and sizes of the partitions come from the partition table the kernel read, not from opening them.
    each(out, "/sys/class/block", "uevent");
    each(out, "/sys/class/block", "size");
    show(out, "input", "/proc/bus/input/devices");
    each(out, "/sys/class/drm", "status");
    each(out, "/sys/class/drm", "modes");
    each(out, "/sys/class/backlight", "max_brightness");
    each(out, "/sys/class/power_supply", "uevent");
    each(out, "/sys/class/remoteproc", "name");
    each(out, "/sys/class/remoteproc", "state");
    each(out, "/sys/class/thermal", "type");
    each(out, "/sys/class/thermal", "temp");
    each(out, "/sys/class/net", "uevent");
    show(out, "waiting devices", "/sys/kernel/debug/devices_deferred");
    // What the kernel before this one left in memory, unless the bootloader cleared it.
    all(out, "/sys/fs/pstore");
    int size = klogctl(3, buffer, sizeof(buffer) - 1);
    if (size > 0) {
        buffer[size] = 0;
        scrub(buffer);
        fprintf(out, "report log:\n%s\n", buffer);
    }
    fprintf(out, "report-result done\n");
    fflush(out);
}

static void put(const char *path, const char *text) {
    int fd = open(path, O_WRONLY | O_CLOEXEC);
    if (fd < 0) return;
    if (write(fd, text, strlen(text)) < 0) perror(path);
    close(fd);
}

static int serial_port(void) {
    static const char gadget[] = "/config/usb_gadget/report";
    struct dirent *entry;
    char name[256] = "";
    DIR *controllers = opendir("/sys/class/udc");
    if (!controllers) return 0;
    while ((entry = readdir(controllers))) if (entry->d_name[0] != '.') snprintf(name, sizeof(name), "%s", entry->d_name);
    closedir(controllers);
    if (!name[0] || mkdir(gadget, 0755) != 0 || chdir(gadget) != 0) return 0;
    put("idVendor", "0x18d1");
    put("idProduct", "0x4ee7");
    mkdir("strings/0x409", 0755);
    put("strings/0x409/product", "boot report");
    mkdir("functions/acm.0", 0755);
    mkdir("configs/c.1", 0755);
    if (symlink("functions/acm.0", "configs/c.1/acm.0") != 0) return 0;
    put("UDC", name);
    return 1;
}

int main(void) {
    mkdir("/dev", 0755);
    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mkdir("/config", 0755);
    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("debugfs", "/sys/kernel/debug", "debugfs", 0, NULL);
    mount("pstore", "/sys/fs/pstore", "pstore", 0, NULL);
    mount("configfs", "/config", "configfs", 0, NULL);
    FILE *console = fopen("/dev/console", "w");
    // A kernel without a text screen has no console here, and only the serial port gets the report.
    if (!console) console = fopen("/dev/null", "w");
    if (!console) return 1;
    // Drivers that wait for one another settle within seconds.
    sleep(10);
    report(console);
    if (load("/proc/cmdline") && strstr(buffer, "report.once")) reboot(LINUX_REBOOT_CMD_POWER_OFF);
    fprintf(console, serial_port() ? "report: send a line to the USB serial port to read this again\n" : "report: no USB serial port\n");
    fflush(console);
    for (;;) {
        char line[64];
        int fd = open("/dev/ttyGS0", O_RDWR | O_CLOEXEC | O_NOCTTY);
        if (fd < 0) {
            sleep(1);
            continue;
        }
        struct termios raw;
        if (tcgetattr(fd, &raw) == 0) {
            cfmakeraw(&raw);
            tcsetattr(fd, TCSANOW, &raw);
        }
        if (read(fd, line, sizeof(line)) > 0) {
            FILE *port = fdopen(fd, "w");
            if (port) {
                report(port);
                fclose(port);
                continue;
            }
        }
        close(fd);
        sleep(1);
    }
}
