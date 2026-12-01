#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/landlock.h>
#include <linux/seccomp.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#include <foundation/runtime_core.h>

struct ruleset_attr {
    uint64_t files;
    uint64_t net;
    uint64_t scope;
};

extern size_t fotone_sandbox_filter(uint32_t arch, uint64_t *out, size_t capacity);

static int pathString(const fdn_string *value, char path[PATH_MAX])
{
    if (value->length >= PATH_MAX)
        return 0;
    memcpy(path, value->data, value->length);
    path[value->length] = '\0';
    return 1;
}

fdn_string fotone_path_slice(const fdn_string *path, uint64_t start, uint64_t end)
{
    if (start >= end || end > path->length)
        return fdn_string_static("", 0);
    const fdn_string span = fdn_string_static(path->data + start, end - start);
    return foundation_runtime_string_copy(&span);
}

bool fotone_env_read(const fdn_string *name, fdn_string *value)
{
    char key[PATH_MAX];
    if (!pathString(name, key))
        return false;
    const char *entry = getenv(key);
    if (!entry)
        return false;
    *value = fdn_string_static(entry, strlen(entry));
    return true;
}

int fotone_no_new_privs(void)
{
    return prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0);
}

int fotone_landlock_version(void)
{
    return syscall(SYS_landlock_create_ruleset, NULL, 0, LANDLOCK_CREATE_RULESET_VERSION);
}

int fotone_landlock_create(uint64_t files, uint64_t net, size_t size)
{
    const struct ruleset_attr attr = { .files = files, .net = net };
    return syscall(SYS_landlock_create_ruleset, &attr, size, 0);
}

int fotone_landlock_restrict(int fd)
{
    return syscall(SYS_landlock_restrict_self, fd, 0);
}

int fotone_open_path(const fdn_string *value)
{
    char path[PATH_MAX];
    if (!pathString(value, path))
        return -1;
    return open(path, O_PATH | O_CLOEXEC);
}

int fotone_path_kind(int fd)
{
    struct statx st;
    if (syscall(SYS_statx, fd, "", AT_EMPTY_PATH, STATX_TYPE, &st) < 0 || !(st.stx_mask & STATX_TYPE))
        return -1;
    return S_ISDIR(st.stx_mode);
}

int fotone_landlock_add(int ruleset, int fd, uint64_t access)
{
    const struct landlock_path_beneath_attr attr = { .allowed_access = access, .parent_fd = fd };
    return syscall(SYS_landlock_add_rule, ruleset, LANDLOCK_RULE_PATH_BENEATH, &attr, 0);
}

void fotone_cache_dir(const fdn_string *value)
{
    char path[PATH_MAX];
    if (pathString(value, path))
        mkdir(path, 0700);
}

int fotone_seccomp(void)
{
#if defined(__x86_64__)
    const uint32_t arch = AUDIT_ARCH_X86_64;
#elif defined(__aarch64__)
    const uint32_t arch = AUDIT_ARCH_AARCH64;
#else
#error "no seccomp arch for this target"
#endif
    uint64_t words[90];
    struct sock_filter filter[90];
    const size_t count = fotone_sandbox_filter(arch, words, sizeof words / sizeof words[0]);
    if (!count)
        return -1;
    for (size_t i = 0; i < count; i++) {
        const uint64_t word = words[i];
        filter[i] = (struct sock_filter){
            .code = (uint16_t)word,
            .jt = (uint8_t)(word >> 16),
            .jf = (uint8_t)(word >> 24),
            .k = (uint32_t)(word >> 32),
        };
    }
    const struct sock_fprog prog = { .len = count, .filter = filter };
    return syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, 0, &prog);
}

uint8_t **fotone_command_alloc(size_t count)
{
    return calloc(count + 1, sizeof(uint8_t *));
}

int fotone_command_set(uint8_t **argv, size_t index, const fdn_string *value)
{
    uint8_t *arg = malloc(value->length + 1);
    if (!arg)
        return -1;
    memcpy(arg, value->data, value->length);
    arg[value->length] = '\0';
    argv[index] = arg;
    return 0;
}

int fotone_command_exec(uint8_t **argv)
{
    execve((const char *)argv[0], (char *const *)argv, environ);
    return -errno;
}

void fotone_command_free(uint8_t **argv)
{
    for (size_t i = 0; argv[i]; i++)
        free(argv[i]);
    free(argv);
}
