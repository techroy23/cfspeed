#ifndef CFSPEED_V_CANCEL_H
#define CFSPEED_V_CANCEL_H
#include <signal.h>
static volatile sig_atomic_t cfspeed_stop = 0;
static void cfspeed_on_signal(int sig) { (void)sig; cfspeed_stop = 1; }
static int cfspeed_install_signals(void) {
    struct sigaction sa = {0};
    sa.sa_handler = cfspeed_on_signal;
    sigemptyset(&sa.sa_mask);
    return sigaction(SIGINT, &sa, 0) || sigaction(SIGTERM, &sa, 0);
}
static int cfspeed_cancelled(void) { return cfspeed_stop != 0; }
#endif
