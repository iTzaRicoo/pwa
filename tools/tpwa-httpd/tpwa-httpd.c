/* tpwa-httpd: minimale webserver voor de app-diensten van Toon op Afstand.
 * Nodig omdat de BusyBox van de Toon (o.a. 1.27.2) geen httpd heeft en lighttpd geen mod_cgi. Doet alleen:
 *   GET/HEAD /cgi-bin/<naam>  (en /cgi-bin/cgi-bin/<naam> voor Tailscale serve)  ->  /bin/sh <docroot>/cgi-bin/<naam> als CGI
 * <naam> is 1 tot 16 kleine letters. Verder niets: geen bestanden, geen mappen, geen andere methodes. Het token controleren de scripts zelf.
 *   tpwa-httpd -p 8099 -h /mnt/data/toon-pwa/www8099 [-a adres]
 * Tot en met versie 3.7 was dit een Go-programma van 5 MB (main.go); dit doet hetzelfde. Bouwen: zie maak.sh. */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

enum { KOP = 16384, SCRIPTS = 4, KLANTEN = 12, REGELS = 60 };
extern char ** environ;
static char dir[400], poort[8] = "8099";
static int beurt[2];                               /* een pijp met SCRIPTS muntjes: hooguit zoveel scripts tegelijk */

static long nu(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (long)t.tv_sec * 1000 + t.tv_nsec / 1000000; }
static int schrijf(int s, const char * b, size_t n) {
    while (n) { struct pollfd p = { s, POLLOUT, 0 }; if (poll(&p, 1, 30000) <= 0) return 0; ssize_t k = write(s, b, n); if (k < 0) { if (errno == EINTR || errno == EAGAIN) continue; return 0; } b += k; n -= (size_t)k; }
    return 1;
}
static void fout(int s, int code, const char * t, int hoofd) {
    char b[300]; int n = snprintf(b, sizeof b, "HTTP/1.1 %d %s\r\nContent-Type: text/plain; charset=utf-8\r\nX-Content-Type-Options: nosniff\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s%s", code, t, (int)strlen(t) + 1, hoofd ? "" : t, hoofd ? "" : "\n");
    schrijf(s, b, (size_t)n);
}
/* de omgeving van een script: alleen wat het nodig heeft */
static char * omg[REGELS + 40]; static int no;
static void zet(const char * k, const char * v) { if (no >= REGELS + 38) return; char * p; if (asprintf(&p, "%s=%s", k, v) > 0) omg[no++] = p; }
static void geef_door(void) {
    for (char ** e = environ; *e; e++) { const char * q = strchr(*e, '='); if (!q) continue; size_t n = (size_t)(q - *e);
#define IS(x) (n == sizeof x - 1 && !memcmp(*e, x, n))
        if ((IS("PATH") || IS("TZ") || IS("HOME") || IS("TOON_LOCAL") || IS("BXT_BIN") || IS("BOILERVALUES") || !strncmp(*e, "TPWA_", 5)) && no < 30) omg[no++] = *e; }
}
static void klant(int s, const struct sockaddr_in6 * van) {
    static char b[KOP + 1]; size_t n = 0; char * eind = NULL; const long t0 = nu();
    while (!eind) { long rest = 10000 - (nu() - t0); struct pollfd p = { s, POLLIN, 0 }; if (rest <= 0 || poll(&p, 1, (int)rest) <= 0) return; ssize_t k = read(s, b + n, KOP - n); if (k <= 0) return; if (memchr(b + n, 0, (size_t)k)) { fout(s, 400, "Bad Request", 0); return; } n += (size_t)k; b[n] = 0; eind = strstr(b, "\r\n\r\n"); if (!eind && n >= KOP) { fout(s, 431, "Request Header Fields Too Large", 0); return; } }
    *eind = 0; char * r = strstr(b, "\r\n"); if (r) { *r = 0; r += 2; }
    char * doel = strchr(b, ' '), * ver = doel ? strchr(doel + 1, ' ') : NULL; if (!ver || strncmp(ver, " HTTP/1.", 8)) { fout(s, 400, "Bad Request", 0); return; } *doel++ = 0; *ver = 0;
    const int hoofd = !strcmp(b, "HEAD"); if (!hoofd && strcmp(b, "GET")) { fout(s, 405, "method not allowed", 0); return; }
    if (!strncmp(doel, "http://", 7)) { doel = strchr(doel + 7, '/'); if (!doel) { fout(s, 404, "404 page not found", hoofd); return; } }
    char vol[KOP]; snprintf(vol, sizeof vol, "%s", doel); char * vraag = strchr(doel, '?'); if (vraag) *vraag++ = 0; else vraag = (char *)"";
    const char * naam = doel; if (strncmp(naam, "/cgi-bin/", 9)) { fout(s, 404, "404 page not found", hoofd); return; } naam += 9; if (!strncmp(naam, "cgi-bin/", 8)) naam += 8;
    size_t l = strlen(naam); int ok = l >= 1 && l <= 16; for (size_t i = 0; i < l && ok; i++) ok = naam[i] >= 'a' && naam[i] <= 'z'; char pad[440]; struct stat st;
    if (ok) { snprintf(pad, sizeof pad, "%s/%s", dir, naam); ok = lstat(pad, &st) == 0 && (S_ISREG(st.st_mode) || (S_ISLNK(st.st_mode) && stat(pad, &st) == 0 && S_ISREG(st.st_mode))); } if (!ok) { fout(s, 404, "404 page not found", hoofd); return; }
    geef_door(); zet("GATEWAY_INTERFACE", "CGI/1.1"); zet("SERVER_SOFTWARE", "tpwa-httpd"); zet("SERVER_PROTOCOL", "HTTP/1.1"); zet("SERVER_PORT", poort); zet("REQUEST_METHOD", b); zet("QUERY_STRING", vraag); zet("REQUEST_URI", vol); zet("SCRIPT_FILENAME", pad); { char q[40]; snprintf(q, sizeof q, "/cgi-bin/%s", naam); zet("SCRIPT_NAME", q); }
    { char a[64] = "", * p = a; inet_ntop(AF_INET6, &van->sin6_addr, a, sizeof a); if (!strncmp(a, "::ffff:", 7)) p = a + 7; zet("REMOTE_ADDR", p); zet("REMOTE_HOST", p); }
    for (int i = 0; r && *r && i < REGELS; i++) {                                   /* kopregels: HTTP_NAAM; een herhaalde regel komt erachter */
        char * v = strstr(r, "\r\n"); if (v) { *v = 0; v += 2; } char * d = strchr(r, ':'); if (d && d > r) { *d++ = 0; while (*d == ' ' || *d == '\t') d++; char k[80] = "HTTP_"; size_t j = 5; int goed = 1; for (const char * c = r; *c && goed; c++) { char u = *c >= 'a' && *c <= 'z' ? (char)(*c - 32) : *c == '-' ? '_' : *c; if (!((u >= 'A' && u <= 'Z') || (u >= '0' && u <= '9') || u == '_') || *c == '_' || j > 70) goed = 0; else k[j++] = u; } k[j] = 0;
            if (goed && strcmp(k, "HTTP_PROXY")) { int al = 0; for (int q = 0; q < no && !al; q++) if (!strncmp(omg[q], k, j) && omg[q][j] == '=') { char * p; if (asprintf(&p, "%s, %s", omg[q], d) > 0) omg[q] = p; al = 1; } if (!al) { zet(k, d); if (!strcmp(k, "HTTP_HOST")) zet("SERVER_NAME", d); } } } r = v; }
    omg[no] = NULL; char m; struct pollfd w = { beurt[0], POLLIN, 0 }; if (poll(&w, 1, 20000) <= 0 || read(beurt[0], &m, 1) != 1) { fout(s, 503, "busy", hoofd); return; }
    int uit[2]; if (pipe(uit)) { if (write(beurt[1], "m", 1) < 0) {} fout(s, 500, "Internal Server Error", hoofd); return; }
    pid_t kind = fork(); if (kind == 0) {
        signal(SIGPIPE, SIG_DFL); signal(SIGCHLD, SIG_DFL); signal(SIGTERM, SIG_DFL); int nul = open("/dev/null", O_RDONLY); if (nul >= 0) dup2(nul, 0); dup2(uit[1], 1); for (int i = 3; i < 64; i++) close(i); if (chdir(dir)) _exit(126);
        char * const arg[] = { (char *)"sh", pad, NULL }; execve("/bin/sh", arg, omg); _exit(127); }
    close(uit[1]); static char h[KOP + 1]; size_t k = 0; char * lijf = NULL; int weg = kind < 0, klaar = 0; const long t1 = nu();
    while (!weg && !klaar) {                                                       /* eerst de kopregels van het script */
        struct pollfd p = { uit[0], POLLIN, 0 }; int g = poll(&p, 1, 500); if (nu() - t1 > 600000) { kill(kind, SIGKILL); weg = 1; break; }
        if (g < 0 && errno != EINTR) break; if (g <= 0) { int x; if (waitpid(kind, &x, WNOHANG) == kind) { kind = -1; p.revents = 0; if (poll(&p, 1, 0) <= 0) break; } continue; }
        ssize_t c = read(uit[0], lijf ? h : h + k, lijf ? sizeof h - 1 : KOP - k); if (c <= 0) { klaar = 1; break; }
        if (lijf) { if (!hoofd && !schrijf(s, h, (size_t)c)) { if (kind > 0) kill(kind, SIGTERM); weg = 1; } continue; }
        k += (size_t)c; h[k] = 0; char * e1 = strstr(h, "\n\n"), * e2 = strstr(h, "\n\r\n"); lijf = e1 && (!e2 || e1 < e2) ? e1 + 2 : e2 ? e2 + 3 : h[0] == '\n' ? h + 1 : NULL; if (!lijf) { if (k >= KOP) break; continue; }
        static char u[KOP + 600]; size_t un = 0; char stat_[80] = "200 OK"; char * q = h; int type = 0; un = (size_t)snprintf(u, sizeof u, "HTTP/1.1 ........");      /* de statusregel komt er straks voor */ (void)un; static char kr[KOP + 200]; size_t kn = 0;
        while (q < lijf) { char * z = strchr(q, '\n'); if (!z) break; char * y = z; while (y > q && (y[-1] == '\r')) y--; size_t ln = (size_t)(y - q); if (!ln) break; if (ln > 7 && !strncasecmp(q, "Status:", 7)) { size_t a = 7; while (a < ln && q[a] == ' ') a++; if (ln - a >= 3 && ln - a < sizeof stat_) { memcpy(stat_, q + a, ln - a); stat_[ln - a] = 0; } } else if (memchr(q, ':', ln)) { if (ln > 13 && !strncasecmp(q, "Content-Type:", 13)) type = 1; if (strncasecmp(q, "Connection:", 11)) { memcpy(kr + kn, q, ln); kn += ln; memcpy(kr + kn, "\r\n", 2); kn += 2; } } q = z + 1; }
        un = (size_t)snprintf(u, sizeof u, "HTTP/1.1 %s%s\r\n%s", stat_, strlen(stat_) == 3 ? " OK" : "", type ? "" : "Content-Type: text/plain; charset=utf-8\r\n"); if (!schrijf(s, u, un) || !schrijf(s, kr, kn) || !schrijf(s, "Connection: close\r\n\r\n", 21)) { if (kind > 0) kill(kind, SIGTERM); weg = 1; break; }
        size_t over = k - (size_t)(lijf - h); if (over && !hoofd && !schrijf(s, lijf, over)) { if (kind > 0) kill(kind, SIGTERM); weg = 1; }
    }
    if (!lijf && !weg) fout(s, 500, "Internal Server Error", hoofd); close(uit[0]); if (kind > 0) { int x; while (waitpid(kind, &x, 0) < 0 && errno == EINTR) {} } if (write(beurt[1], "m", 1) < 0) {}
}
int main(int c, char ** v) {
    const char * root = "/mnt/data/toon-pwa/www8099", * adr = ""; for (int i = 1; i + 1 < c; i += 2) { if (!strcmp(v[i], "-p")) snprintf(poort, sizeof poort, "%s", v[i + 1]); else if (!strcmp(v[i], "-h")) root = v[i + 1]; else if (!strcmp(v[i], "-a")) adr = v[i + 1]; else { fprintf(stderr, "gebruik: tpwa-httpd -p poort -h map [-a adres]\n"); return 2; } }
    char * vol = realpath(root, NULL); if (!vol) { fprintf(stderr, "map %s bestaat niet\n", root); return 1; } if (snprintf(dir, sizeof dir, "%s/cgi-bin", vol) >= (int)sizeof dir) return 1; signal(SIGPIPE, SIG_IGN);
    int een = 1, uitv = 0, s = socket(AF_INET6, SOCK_STREAM, 0); struct sockaddr_in6 a; memset(&a, 0, sizeof a); a.sin6_family = AF_INET6; a.sin6_port = htons((unsigned short)atoi(poort)); a.sin6_addr = in6addr_any; struct sockaddr_in a4; memset(&a4, 0, sizeof a4); a4.sin_family = AF_INET; a4.sin_port = a.sin6_port; if (adr[0]) { if (inet_pton(AF_INET, adr, &a4.sin_addr) != 1) return 2; char m[80]; snprintf(m, sizeof m, "::ffff:%s", adr); inet_pton(AF_INET6, m, &a.sin6_addr); }
    int r = -1; if (s >= 0) { setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &een, sizeof een); setsockopt(s, IPPROTO_IPV6, IPV6_V6ONLY, &uitv, sizeof uitv); r = bind(s, (struct sockaddr *)&a, sizeof a); if (r && errno != EADDRINUSE) { close(s); s = -1; } }
    if (s < 0) { s = socket(AF_INET, SOCK_STREAM, 0); setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &een, sizeof een); r = bind(s, (struct sockaddr *)&a4, sizeof a4); }      /* een Toon 1 zonder IPv6 */
    if (r || listen(s, 16)) { perror("poort"); return 1; } fcntl(s, F_SETFD, FD_CLOEXEC); if (pipe(beurt)) return 1; for (int i = 0; i < SCRIPTS; i++) if (write(beurt[1], "m", 1) != 1) return 1; fprintf(stderr, "tpwa-httpd op :%s, scripts uit %s\n", poort, dir);
    for (int bezig = 0;;) {
        int x; while (bezig && waitpid(-1, &x, WNOHANG) > 0) bezig--; while (bezig >= KLANTEN) if (waitpid(-1, &x, 0) > 0) bezig--; struct pollfd p = { s, POLLIN, 0 }; if (poll(&p, 1, bezig ? 1000 : -1) <= 0) continue;
        struct sockaddr_storage van; memset(&van, 0, sizeof van); socklen_t l = sizeof van; int k = accept(s, (struct sockaddr *)&van, &l); if (k < 0) { if (errno == EMFILE || errno == ENFILE || errno == ENOMEM) sleep(1); continue; }
        struct sockaddr_in6 z; memset(&z, 0, sizeof z); if (van.ss_family == AF_INET) { struct sockaddr_in q; memcpy(&q, &van, sizeof q); z.sin6_addr.s6_addr[10] = z.sin6_addr.s6_addr[11] = 255; memcpy(z.sin6_addr.s6_addr + 12, &q.sin_addr, 4); } else memcpy(&z, &van, sizeof z);
        pid_t f = fork(); if (f == 0) { close(s); klant(k, &z); shutdown(k, SHUT_WR); char w[256]; struct pollfd q = { k, POLLIN, 0 }; if (poll(&q, 1, 200) > 0 && read(k, w, sizeof w) < 0) {} _exit(0); } if (f > 0) bezig++; close(k); }
}
