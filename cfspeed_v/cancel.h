#ifndef CFSPEED_V_CANCEL_H
#define CFSPEED_V_CANCEL_H
#include <signal.h>
#include <arpa/inet.h>
#include <string.h>
#include <stdio.h>
#include <sys/resource.h>
#include <unistd.h>
#include <stdlib.h>
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>
#include <sys/stat.h>
#include <stdint.h>
extern char **environ;
static int cfspeed_ip_family(const char *s) { unsigned char b[16]; if (inet_pton(AF_INET,s,b)==1) return 4; if (inet_pton(AF_INET6,s,b)==1) return 6; return 0; }
static int cfspeed_ip_equal(const char *a,const char *b) { unsigned char x[16],y[16]; int f=cfspeed_ip_family(a); if (!f || f!=cfspeed_ip_family(b)) return 0; int af=f==4?AF_INET:AF_INET6; return inet_pton(af,a,x)==1 && inet_pton(af,b,y)==1 && memcmp(x,y,f==4?4:16)==0; }
static volatile sig_atomic_t cfspeed_stop = 0;
static void cfspeed_on_signal(int sig) { (void)sig; cfspeed_stop = 1; }
static int cfspeed_install_signals(void) {
    struct sigaction sa = {0};
    sa.sa_handler = cfspeed_on_signal;
    sigemptyset(&sa.sa_mask);
    if (sigaction(SIGINT, &sa, 0) || sigaction(SIGTERM, &sa, 0)) return -1;
    sa.sa_handler = SIG_IGN;
    return sigaction(SIGPIPE, &sa, 0);
}
static int cfspeed_cancelled(void) { return cfspeed_stop != 0; }
static int cfspeed_write_stdout(const char *s, int n) {
    if (n < 0 || fwrite(s, 1, (size_t)n, stdout) != (size_t)n) return -1;
    if (fputc('\n', stdout) == EOF) return -1;
    return fflush(stdout) == EOF || ferror(stdout) ? -1 : 0;
}
static int cfspeed_resource_preflight(void) {
    struct rlimit lim;
    if (getrlimit(RLIMIT_NOFILE, &lim) != 0 || lim.rlim_cur < 32) return -1;
    if (access("/usr/bin/curl", X_OK) || access("/usr/bin/dd", X_OK)) return -1;
    return 0;
}
/* Private workspace and exact child ownership; no shell output parsing. */
static int cfspeed_make_workdir(char *buffer, int capacity) {
    const char pattern[] = "/tmp/cfspeed-v-XXXXXXXX";
    if (capacity < (int)sizeof(pattern)) return -1;
    memcpy(buffer, pattern, sizeof(pattern));
    if (!mkdtemp(buffer)) return -1;
    return (int)strlen(buffer);
}
/* Exact child ownership, bounded argument count, no shell or nullable V process handle. */
static int cfspeed_spawn_child(char *const argv[], const char *stats) {
    posix_spawn_file_actions_t actions;
    if (posix_spawn_file_actions_init(&actions)) return -1;
    int rc = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    if (!rc) rc = posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, stats ? stats : "/dev/null", stats ? O_WRONLY | O_CREAT | O_EXCL : O_WRONLY, 0600);
    if (!rc) rc = posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    pid_t pid = -1;
    if (!rc) rc = posix_spawn(&pid, argv[0], &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    return rc ? -1 : (int)pid;
}
static int cfspeed_curl_spawn(void *raw, int count, const char *stats) {
    if (!raw || !stats || count <= 0 || count > 126) return -1;
    char **input = (char **)raw;
    char *argv[128];
    argv[0] = "/usr/bin/curl";
    for (int i = 0; i < count; ++i) {
        if (!input[i]) return -1;
        argv[i + 1] = input[i];
    }
    argv[count + 1] = NULL;
    return cfspeed_spawn_child(argv, stats);
}
/* -1 running; otherwise exact exit status, 128+signal, or 127 on wait failure. */
static int cfspeed_child_poll(int pid) {
    if (pid <= 0) return 127;
    int status;
    pid_t result;
    do { result = waitpid((pid_t)pid, &status, WNOHANG); } while (result < 0 && errno == EINTR);
    if (result < 0) return 127;
    if (!result) return -1;
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 127;
}
static int cfspeed_payload_spawn(const char *path, int size) {
    char output[4096], count[64];
    int n = snprintf(output, sizeof(output), "of=%s", path);
    if (n < 0 || n >= (int)sizeof(output)) return -1;
    n = snprintf(count, sizeof(count), "count=%d", size);
    if (n < 0 || n >= (int)sizeof(count)) return -1;
    char *args[] = {"/usr/bin/dd", "if=/dev/urandom", output, "bs=64K", count,
                    "iflag=count_bytes,fullblock", "status=none", NULL};
    return cfspeed_spawn_child(args, NULL);
}
/* 0 running, 1 successful, 2 unsuccessful, -1 wait failure. */
static int cfspeed_payload_poll(int pid) {
    int status;
    pid_t result;
    do { result = waitpid((pid_t)pid, &status, WNOHANG); } while (result < 0 && errno == EINTR);
    if (result < 0) return -1;
    if (!result) return 0;
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 ? 1 : 2;
}
static void cfspeed_payload_stop(int pid) {
    int status;
    if (pid <= 0) return;
    pid_t result;
    do { result = waitpid((pid_t)pid, &status, WNOHANG); } while (result < 0 && errno == EINTR);
    if (result != 0) return;
    kill((pid_t)pid, SIGKILL);
    while (waitpid((pid_t)pid, &status, 0) < 0 && errno == EINTR) {}
}
static int cfspeed_payload_valid(const char *path, int size) {
    struct stat st;
    return stat(path, &st) == 0 && S_ISREG(st.st_mode) && st.st_size == (off_t)size;
}
static int64_t cfspeed_file_size(const char *path) {
    struct stat st;
    if (stat(path, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size < 0) return -1;
    return (int64_t)st.st_size;
}
#endif
