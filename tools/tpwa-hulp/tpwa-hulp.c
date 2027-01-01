/* tpwa-hulp: twee dingen die de Toon zelf niet kan. Nodig voor Toon op Afstand 4.
 *   tpwa-hulp sleutel <bestand>                                     maakt (eenmalig) de sleutel waarmee de Toon zijn meldingen ondertekent, en toont het openbare deel
 *   tpwa-hulp push <sleutel> <endpoint> <p256dh> <auth> <uitvoer>   versleutelt stdin voor een telefoon (RFC 8291, aes128gcm) en toont de Authorization-regel (RFC 8292).
 *                                                                   Versturen doet curl. Google, Apple en Mozilla geven het door maar kunnen het niet lezen.
 *   tpwa-hulp wek <adres>... | rond                                 stuurt een leeg pakketje naar die adressen (rond: het hele thuisnetwerk), zodat /proc/net/arp zegt wie er is
 * Er wordt niets ontvangen of geopend: geen poort, geen netwerkdienst. Versleuteling: BearSSL (MIT), zie THIRD-PARTY.md. Bouwen: maak.sh. */
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include "bearssl.h"

enum { MAXTEKST = 3000 };
static const char A64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
static int stuk(const char * t) { fprintf(stderr, "%s\n", t); return 1; }
static size_t b64(char * o, const unsigned char * p, size_t n) {      /* base64url zonder opvulling */
    size_t k = 0; for (size_t i = 0; i < n; i += 3) { unsigned v = (unsigned)p[i] << 16 | (i + 1 < n ? (unsigned)p[i + 1] << 8 : 0) | (i + 2 < n ? p[i + 2] : 0); o[k++] = A64[v >> 18]; o[k++] = A64[v >> 12 & 63]; if (i + 1 < n) o[k++] = A64[v >> 6 & 63]; if (i + 2 < n) o[k++] = A64[v & 63]; } o[k] = 0; return k;
}
static int d64(unsigned char * o, size_t max, const char * s) {       /* -> lengte, of -1. Ook gewone base64 */
    unsigned v = 0; int b = 0; size_t k = 0;
    for (; *s && *s != '='; s++) { const char c = *s == '+' ? '-' : *s == '/' ? '_' : *s, * q = strchr(A64, c); if (!q) return -1; v = (v << 6 | (unsigned)(q - A64)) & 0xffffff; b += 6; if (b >= 8) { b -= 8; if (k >= max) return -1; o[k++] = (unsigned char)(v >> b); } } return (int)k;
}
static int wild(void * p, size_t n) { int f = open("/dev/urandom", O_RDONLY); size_t k = 0; if (f < 0) return 0; while (k < n) { ssize_t r = read(f, (char *)p + k, n - k); if (r <= 0) break; k += (size_t)r; } close(f); return k == n; }
static int zaad(br_hmac_drbg_context * r) { unsigned char z[48]; if (!wild(z, sizeof z)) return 0; br_hmac_drbg_init(r, &br_sha256_vtable, z, sizeof z); memset(z, 0, sizeof z); return 1; }
static int paar(br_hmac_drbg_context * r, unsigned char geheim[32], unsigned char open_[65]) {
    br_ec_private_key k; unsigned char b[BR_EC_KBUF_PRIV_MAX_SIZE]; if (br_ec_keygen(&r->vtable, &br_ec_p256_m31, &k, b, BR_EC_secp256r1) != 32) return 0; memcpy(geheim, k.x, 32); memset(b, 0, sizeof b);
    return br_ec_p256_m31.mulgen(open_, geheim, 32, BR_EC_secp256r1) == 65;
}
static int lees_sleutel(const char * f, unsigned char x[32]) { int d = open(f, O_RDONLY); if (d < 0) return 0; unsigned char e; int ok = read(d, x, 32) == 32 && read(d, &e, 1) == 0; close(d); return ok; }

static int sleutel(const char * f) {
    unsigned char x[32], q[65]; char o[100], t[420]; br_hmac_drbg_context r;
    if (!lees_sleutel(f, x)) {
        if (!zaad(&r) || !paar(&r, x, q)) return stuk("geen sleutel te maken"); if (snprintf(t, sizeof t, "%s.nieuw", f) >= (int)sizeof t) return stuk("pad te lang");
        int d = open(t, O_WRONLY | O_CREAT | O_TRUNC, 0600); if (d < 0) return stuk("sleutel niet te bewaren"); int ok = write(d, x, 32) == 32; if (close(d) != 0) ok = 0; if (!ok || rename(t, f) != 0) { unlink(t); return stuk("sleutel niet te bewaren"); }
    } else if (br_ec_p256_m31.mulgen(q, x, 32, BR_EC_secp256r1) != 65) return stuk("sleutel beschadigd");
    memset(x, 0, sizeof x); b64(o, q, 65); puts(o); return 0;
}
static void hmac(const void * k, size_t kn, const void * a, size_t an, const void * b, size_t bn, unsigned char o[32]) { br_hmac_key_context c; br_hmac_context h; br_hmac_key_init(&c, &br_sha256_vtable, k, kn); br_hmac_init(&h, &c, 32); br_hmac_update(&h, a, an); if (bn) br_hmac_update(&h, b, bn); br_hmac_out(&h, o); }
/* een blok van HKDF is genoeg: nooit meer dan 32 bytes nodig */
static void uitbreiden(const unsigned char prk[32], const void * info, size_t n, unsigned char o[32]) { static const unsigned char een = 1; hmac(prk, 32, info, n, &een, 1, o); }

static int push(char ** a) {
    unsigned char vx[32], vq[65], ua[66], au[20], ex[32], eq[65], z[65], prk[32], ikm[32], cek[32], non[32], zout[16], info[144], tekst[MAXTEKST + 1], kop[86], tag[16]; br_hmac_drbg_context r;
    if (!lees_sleutel(a[0], vx) || br_ec_p256_m31.mulgen(vq, vx, 32, BR_EC_secp256r1) != 65) return stuk("sleutel niet te lezen");
    if (d64(ua, sizeof ua, a[2]) != 65 || ua[0] != 4 || d64(au, sizeof au, a[3]) != 16) return stuk("sleutels van de telefoon kloppen niet");
    const char * e = a[1]; if (strncmp(e, "https://", 8)) return stuk("endpoint moet https zijn"); size_t hl = strcspn(e + 8, "/"); if (!hl || hl > 120) return stuk("endpoint klopt niet"); for (size_t i = 0; e[i]; i++) if (e[i] <= 32 || e[i] == '"' || e[i] == '\\' || (unsigned char)e[i] > 126) return stuk("endpoint klopt niet");
    size_t n = 0; ssize_t g; while (n < MAXTEKST && (g = read(0, tekst + n, MAXTEKST - n)) > 0) n += (size_t)g; if (!n) return stuk("geen tekst"); tekst[n++] = 2;      /* 2 = laatste stuk */
    if (!zaad(&r) || !paar(&r, ex, eq) || !wild(zout, 16)) return stuk("geen toeval");
    memcpy(z, ua, 65); if (!br_ec_p256_m31.mul(z, 65, ex, 32, BR_EC_secp256r1)) return stuk("sleutels van de telefoon kloppen niet");
    hmac(au, 16, z + 1, 32, NULL, 0, prk); memcpy(info, "WebPush: info", 14); memcpy(info + 14, ua, 65); memcpy(info + 79, eq, 65); uitbreiden(prk, info, 144, ikm);
    hmac(zout, 16, ikm, 32, NULL, 0, prk); uitbreiden(prk, "Content-Encoding: aes128gcm", 28, cek); uitbreiden(prk, "Content-Encoding: nonce", 24, non);
    br_aes_ct_ctr_keys ak; br_gcm_context gc; br_aes_ct_ctr_init(&ak, cek, 16); br_gcm_init(&gc, &ak.vtable, br_ghash_ctmul32); br_gcm_reset(&gc, non, 12); br_gcm_flip(&gc); br_gcm_run(&gc, 1, tekst, n); br_gcm_get_tag(&gc, tag);
    memcpy(kop, zout, 16); kop[16] = 0; kop[17] = 0; kop[18] = 16; kop[19] = 0; kop[20] = 65; memcpy(kop + 21, eq, 65);
    int d = open(a[4], O_WRONLY | O_CREAT | O_TRUNC, 0600); if (d < 0) return stuk("uitvoer niet te schrijven"); int ok = write(d, kop, 86) == 86 && write(d, tekst, n) == (ssize_t)n && write(d, tag, 16) == 16; if (close(d) != 0 || !ok) { unlink(a[4]); return stuk("uitvoer niet te schrijven"); }
    /* wie stuurt dit: een JWT (ES256), twaalf uur geldig, alleen voor deze dienst */
    char b[400], j[1000], s[100], o[100]; int k = snprintf(b, sizeof b, "{\"aud\":\"%.*s\",\"exp\":%ld,\"sub\":\"https://github.com/iTzaRicoo/pwa\"}", (int)(8 + hl), e, (long)time(NULL) + 43200); size_t m = b64(j, (const unsigned char *)"{\"typ\":\"JWT\",\"alg\":\"ES256\"}", 27); j[m++] = '.'; m += b64(j + m, (const unsigned char *)b, (size_t)k);
    unsigned char h[32], sig[64]; br_sha256_context c; br_sha256_init(&c); br_sha256_update(&c, j, m); br_sha256_out(&c, h); br_ec_private_key pk = { BR_EC_secp256r1, vx, 32 }; if (br_ecdsa_i31_sign_raw(&br_ec_p256_m31, &br_sha256_vtable, h, &pk, sig) != 64) return stuk("ondertekenen lukt niet");
    b64(s, sig, 64); b64(o, vq, 65); printf("vapid t=%s.%s, k=%s\n", j, s, o); memset(vx, 0, sizeof vx); memset(ex, 0, sizeof ex); return 0;
}
static int prive(unsigned a) { return a >> 24 == 10 || a >> 20 == 0xac1 || a >> 16 == 0xc0a8 || a >> 16 == 0xa9fe; }
static void por(int s, unsigned a) { struct sockaddr_in z; memset(&z, 0, sizeof z); z.sin_family = AF_INET; z.sin_port = htons(9); z.sin_addr.s_addr = htonl(a); if (sendto(s, "", 0, MSG_DONTWAIT, (struct sockaddr *)&z, sizeof z) < 0) { /* vol of onbekend: de volgende ronde weer */ } }
static int wek(int n, char ** a) {
    int s = socket(AF_INET, SOCK_DGRAM, 0), w = 0; if (s < 0) return 1;
    for (int i = 0; i < n; i++) { struct in_addr q; if (inet_pton(AF_INET, a[i], &q) == 1 && prive(ntohl(q.s_addr))) { por(s, ntohl(q.s_addr)); w++; } } close(s); return w ? 0 : 1;
}
static int rond(void) {
    int s = socket(AF_INET, SOCK_DGRAM, 0); struct sockaddr_in a; socklen_t l = sizeof a; if (s < 0) return 1; memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_port = htons(9); a.sin_addr.s_addr = htonl(0xc0000201);      /* er gaat niets heen: dit zegt alleen welk adres wij zelf gebruiken */
    unsigned ik = connect(s, (struct sockaddr *)&a, sizeof a) == 0 && getsockname(s, (struct sockaddr *)&a, &l) == 0 ? ntohl(a.sin_addr.s_addr) : 0; close(s); if (!prive(ik)) return stuk("geen thuisnetwerk"); if ((s = socket(AF_INET, SOCK_DGRAM, 0)) < 0) return 1;
    for (unsigned h = 1; h < 255; h++) { if (((ik & 0xffffff00u) | h) != ik) por(s, (ik & 0xffffff00u) | h); if (h % 16 == 0) usleep(40000); } close(s); return 0;
}
int main(int c, char ** v) {
    umask(077); if (c == 3 && !strcmp(v[1], "sleutel")) return sleutel(v[2]); if (c == 7 && !strcmp(v[1], "push")) return push(v + 2); if (c >= 3 && !strcmp(v[1], "wek")) return wek(c - 2, v + 2); if (c == 2 && !strcmp(v[1], "rond")) return rond();
    fprintf(stderr, "gebruik: tpwa-hulp sleutel <bestand> | push <sleutel> <endpoint> <p256dh> <auth> <uitvoer> | wek <adres>... | rond\n"); return 2;
}
