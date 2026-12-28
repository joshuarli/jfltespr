// PID 1 of a throwaway guest: loads Android's own BPF objects through libbpf and reports, per program,
// whether the kernel accepted it and whether it was compiled to machine code. The `@funcs` objects need JIT
// features that ARMv7 lacks, so they are reported without deciding the result.
#include <bpf/bpf.h>
#include <bpf/libbpf.h>
#include <dirent.h>
#include <errno.h>
#include <gelf.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>

#include "bpf_map_def.h"

#define KVER(a, b, c) (((a) << 24) + ((b) << 16) + (c))

static unsigned kernel_version;
static char last_log[512];

static int keep_log(enum libbpf_print_level level, const char *format, va_list arguments) {
    if (level == LIBBPF_WARN) vsnprintf(last_log, sizeof(last_log), format, arguments);
    return 0;
}

static const void *section(Elf *elf, const char *wanted, size_t *size) {
    size_t names;
    if (elf_getshdrstrndx(elf, &names)) return NULL;
    for (Elf_Scn *scn = NULL; (scn = elf_nextscn(elf, scn));) {
        GElf_Shdr header;
        if (!gelf_getshdr(scn, &header)) continue;
        const char *name = elf_strptr(elf, names, header.sh_name);
        if (!name || strcmp(name, wanted)) continue;
        Elf_Data *data = elf_rawdata(scn, NULL);
        if (!data) return NULL;
        *size = data->d_size;
        return data->d_buf;
    }
    return NULL;
}

// Android names the definition of program `x` with the symbol `x_def` in `.android_progs`.
static const struct bpf_prog_def *definition(Elf *elf, const char *program, const struct bpf_prog_def *progs, size_t count) {
    char wanted[256];
    snprintf(wanted, sizeof(wanted), "%s_def", program);
    for (Elf_Scn *scn = NULL; (scn = elf_nextscn(elf, scn));) {
        GElf_Shdr header;
        if (!gelf_getshdr(scn, &header) || header.sh_type != SHT_SYMTAB) continue;
        Elf_Data *data = elf_getdata(scn, NULL);
        for (size_t i = 0; data && i < header.sh_size / header.sh_entsize; i++) {
            GElf_Sym symbol;
            if (!gelf_getsym(data, (int)i, &symbol)) continue;
            const char *name = elf_strptr(elf, header.sh_link, symbol.st_name);
            size_t index = symbol.st_value / sizeof(*progs);
            if (name && !strcmp(name, wanted) && index < count) return &progs[index];
        }
    }
    return NULL;
}

static bool in_range(unsigned minimum, unsigned maximum) {
    return kernel_version >= minimum && kernel_version < maximum;
}

static bool at_this_api(int minimum, int maximum) {
    return NETBPFLOAD_26Q4_VER >= minimum && NETBPFLOAD_26Q4_VER < maximum;
}

static const char *name_of(const char *pin, unsigned index) {
    return index < BPF_DEF_CHAR_ARRAY_SIZE ? pin + index : "";
}

static int missing;

// Reports each program that has versions for other kernels or releases but none for this one. A program whose last
// version ends before this kernel is one Android retired, and does not count.
static int uncovered(const struct bpf_prog_def *progs, size_t count, const char *label) {
    int absent = 0;
    for (size_t i = 0; i < count; i++) {
        const char *name = name_of(progs[i].pin_location, progs[i].name_idx);
        bool covered = false;
        bool first = true;
        bool retired = true;
        for (size_t j = 0; j < count; j++) {
            if (strcmp(name, name_of(progs[j].pin_location, progs[j].name_idx))) continue;
            if (j < i) first = false;
            if (progs[j].max_kver > kernel_version) retired = false;
            if (at_this_api(progs[j].min_api_level_full, progs[j].max_api_level_full) &&
                in_range(progs[j].min_kver, progs[j].max_kver))
                covered = true;
        }
        if (first && !covered) {
            printf("probe %s/%s %s\n", label, name, retired ? "RETIRED BEFORE THIS KERNEL" : "NO VERSION FOR THIS KERNEL");
            absent += !retired;
        }
    }
    return absent;
}

static struct bpf_object *open_object(const char *path, const char *only) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    Elf *elf = elf_begin(fd, ELF_C_READ, NULL);
    size_t map_bytes = 0;
    size_t prog_bytes = 0;
    const struct bpf_map_def *maps = section(elf, ".android_maps", &map_bytes);
    const struct bpf_prog_def *progs = section(elf, ".android_progs", &prog_bytes);
    struct bpf_object *object = bpf_object__open_file(path, NULL);
    if (!object) {
        printf("probe-info %s open failed errno=%d %s\n", path, errno, last_log);
        return NULL;
    }
    for (size_t i = 0; i < map_bytes / sizeof(*maps); i++) {
        struct bpf_map *map = bpf_object__find_map_by_name(object, name_of(maps[i].pin_location, maps[i].name_idx));
        if (!map) continue;
        if (!at_this_api(maps[i].min_api_level_full, maps[i].max_api_level_full) || !in_range(maps[i].min_kver, maps[i].max_kver)) {
            bpf_map__set_autocreate(map, false);
            continue;
        }
        bpf_map__set_type(map, maps[i].type);
        bpf_map__set_map_flags(map, maps[i].map_flags);
    }
    if (!only && !strstr(path, "@funcs")) missing += uncovered(progs, prog_bytes / sizeof(*progs), path);
    struct bpf_program *program;
    bpf_object__for_each_program(program, object) {
        const struct bpf_prog_def *def = definition(elf, bpf_program__name(program), progs, prog_bytes / sizeof(*progs));
        if (!def) {
            printf("probe-info %s has no Android definition\n", bpf_program__name(program));
            missing++;
        }
        bool wanted = def && at_this_api(def->min_api_level_full, def->max_api_level_full) &&
                      in_range(def->min_kver, def->max_kver);
        if (def) {
            bpf_program__set_type(program, def->type);
            bpf_program__set_expected_attach_type(program, def->attach_type);
        }
        bpf_program__set_autoload(program, wanted && (!only || !strcmp(only, bpf_program__name(program))));
    }
    elf_end(elf);
    close(fd);
    return object;
}

static int check_object(const char *path, const char *label) {
    struct bpf_object *listing = open_object(path, NULL);
    if (!listing) return 1;
    const bool decides = !strstr(label, "@funcs");
    int bad = 0;
    int accepted = 0;
    int compiled = 0;
    int total = 0;
    struct bpf_program *program;
    bpf_object__for_each_program(program, listing) {
        if (!bpf_program__autoload(program)) continue;
        total++;
        const char *name = bpf_program__name(program);
        struct bpf_object *object = open_object(path, name);
        last_log[0] = 0;
        int result = object ? bpf_object__load(object) : -EINVAL;
        if (result) {
            char *end = strchr(last_log, '\n');
            if (end) *end = 0;
            printf("probe %s/%s REJECTED error=%d %s\n", label, name, -result, last_log);
            if (decides) bad++;
        } else {
            struct bpf_prog_info info = {0};
            __u32 length = sizeof(info);
            int fd = bpf_program__fd(bpf_object__find_program_by_name(object, name));
            if (bpf_obj_get_info_by_fd(fd, &info, &length)) info.jited_prog_len = 0;
            accepted++;
            if (info.jited_prog_len) compiled++;
            printf("probe %s/%s %s jit=%u xlated=%u\n", label, name, info.jited_prog_len ? "COMPILED" : "INTERPRETED",
                   info.jited_prog_len, info.xlated_prog_len);
        }
        bpf_object__close(object);
    }
    if (total == 0) bad++;
    printf("probe-object %s wanted=%d accepted=%d compiled=%d\n", label, total, accepted, compiled);
    bpf_object__close(listing);
    return bad;
}

int main(void) {
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("bpf", "/sys/fs/bpf", "bpf", 0, NULL);
    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
    setvbuf(stdout, NULL, _IOLBF, 0);
    struct rlimit unlimited = {RLIM_INFINITY, RLIM_INFINITY};
    setrlimit(RLIMIT_MEMLOCK, &unlimited);
    unsigned a = 0;
    unsigned b = 0;
    unsigned c = 0;
    FILE *release = fopen("/proc/sys/kernel/osrelease", "re");
    if (!release || fscanf(release, "%u.%u.%u", &a, &b, &c) != 3) puts("probe-info cannot read the kernel version");
    if (release) fclose(release);
    kernel_version = KVER(a, b, c);
    int jit = open("/proc/sys/net/core/bpf_jit_enable", O_WRONLY | O_CLOEXEC);
    if (jit < 0 || write(jit, "1\n", 2) != 2) puts("probe-info cannot enable the BPF JIT");
    close(jit);
    libbpf_set_print(keep_log);
    elf_version(EV_CURRENT);
    printf("probe-info kernel=%u.%u.%u pointer_bits=%zu\n", a, b, c, sizeof(void *) * 8);
    int bad = 0;
    struct dirent **entries;
    int count = scandir("/bpf", &entries, NULL, alphasort);
    for (int i = 0; i < count; i++) {
        if (entries[i]->d_name[0] == '.') continue;
        char path[512];
        snprintf(path, sizeof(path), "/bpf/%s", entries[i]->d_name);
        bad += check_object(path, entries[i]->d_name);
    }
    printf("probe-result %s failures=%d\n", bad == 0 && missing == 0 && count > 2 ? "PASS" : "FAIL", bad + missing);
    sync();
    reboot(RB_POWER_OFF);
    return 1;
}
