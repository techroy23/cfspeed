/* CI-only Linux fault injection; no production use. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <netdb.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <unistd.h>

static int mode_is(const char *name) {
    const char *mode = getenv("CFSPEED_TEST_FAULT");
    return mode && strcmp(mode, name) == 0;
}
static int is_exe(const char *name) {
    char exe[4096];
    ssize_t n = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
    if (n < 0) return 0;
    exe[n] = 0;
    const char *base = strrchr(exe, '/');
    return base && strcmp(base + 1, name) == 0;
}
int getaddrinfo(const char *node, const char *service, const struct addrinfo *hints, struct addrinfo **result) {
    int (*real)(const char *, const char *, const struct addrinfo *, struct addrinfo **) = dlsym(RTLD_NEXT, "getaddrinfo");
    if (mode_is("dns") && node && strcmp(node, "cfspeed-test.invalid") == 0) {
        sleep(30);
        return EAI_AGAIN;
    }
    return real(node, service, hints, result);
}
ssize_t write(int fd, const void *buffer, size_t count) {
    ssize_t (*real)(int, const void *, size_t) = dlsym(RTLD_NEXT, "write");
    if (mode_is("enospc") && is_exe("dd") && fd == STDOUT_FILENO) {
        errno = ENOSPC;
        return -1;
    }
    return real(fd, buffer, count);
}
pid_t fork(void) {
    pid_t (*real)(void) = dlsym(RTLD_NEXT, "fork");
    if (mode_is("spawn") && is_exe("cfspeed-v")) {
        errno = EAGAIN;
        return -1;
    }
    return real();
}
int posix_spawn(pid_t *pid, const char *path, const posix_spawn_file_actions_t *actions,
                const posix_spawnattr_t *attrs, char *const argv[], char *const envp[]) {
    int (*real)(pid_t *, const char *, const posix_spawn_file_actions_t *, const posix_spawnattr_t *, char *const [], char *const []) = dlsym(RTLD_NEXT, "posix_spawn");
    if (mode_is("spawn") && is_exe("cfspeed-v")) return EAGAIN;
    return real(pid, path, actions, attrs, argv, envp);
}
int posix_spawnp(pid_t *pid, const char *path, const posix_spawn_file_actions_t *actions,
                 const posix_spawnattr_t *attrs, char *const argv[], char *const envp[]) {
    int (*real)(pid_t *, const char *, const posix_spawn_file_actions_t *, const posix_spawnattr_t *, char *const [], char *const []) = dlsym(RTLD_NEXT, "posix_spawnp");
    if (mode_is("spawn") && is_exe("cfspeed-v")) return EAGAIN;
    return real(pid, path, actions, attrs, argv, envp);
}
