#ifndef CFSPEED_V_CANCEL_H
#define CFSPEED_V_CANCEL_H
#include <signal.h>
#include <arpa/inet.h>
#include <string.h>
static int cfspeed_ip_family(const char *s) { unsigned char b[16]; if (inet_pton(AF_INET,s,b)==1) return 4; if (inet_pton(AF_INET6,s,b)==1) return 6; return 0; }
static int cfspeed_ip_equal(const char *a,const char *b) { unsigned char x[16],y[16]; int f=cfspeed_ip_family(a); if (!f || f!=cfspeed_ip_family(b)) return 0; int af=f==4?AF_INET:AF_INET6; return inet_pton(af,a,x)==1 && inet_pton(af,b,y)==1 && memcmp(x,y,f==4?4:16)==0; }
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
