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
static int cfspeed_payload_spawn(const char *path, int size) {
    char output[4096], count[64];
    int n = snprintf(output, sizeof(output), "of=%s", path);
    if (n < 0 || n >= (int)sizeof(output)) return -1;
    n = snprintf(count, sizeof(count), "count=%d", size);
    if (n < 0 || n >= (int)sizeof(count)) return -1;
    char *args[] = {"/usr/bin/dd", "if=/dev/urandom", output, "bs=64K", count,
                    "iflag=count_bytes,fullblock", "status=none", NULL};
    posix_spawn_file_actions_t actions;
    if (posix_spawn_file_actions_init(&actions)) return -1;
    int rc = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    if (!rc) rc = posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0);
    if (!rc) rc = posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    pid_t pid = -1;
    if (!rc) rc = posix_spawn(&pid, args[0], &actions, NULL, args, environ);
    posix_spawn_file_actions_destroy(&actions);
    return rc ? -1 : (int)pid;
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
    kill((pid_t)pid, SIGKILL);
    while (waitpid((pid_t)pid, &status, 0) < 0 && errno == EINTR) {}
}
static int cfspeed_payload_valid(const char *path, int size) {
    struct stat st;
    return stat(path, &st) == 0 && S_ISREG(st.st_mode) && st.st_size == (off_t)size;
}
#endif
