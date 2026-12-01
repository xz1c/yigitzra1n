#include <sys/types.h>
#include <sys/socket.h>
#include <netdb.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdio.h>
#include <stdarg.h>
#include <pthread.h>
#include <curl/curl.h>
#include <CommonCrypto/CommonDigest.h>

#define DYLD_INTERPOSE(_replacement, _replacee) \
   __attribute__((used)) static struct { const void *replacement; const void *replacee; } _interpose_##_replacee \
   __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&_replacement, (const void *)(unsigned long)&_replacee };

int my_getaddrinfo(const char *hostname, const char *servname, const struct addrinfo *hints, struct addrinfo **res) {
    if (hostname) {
        if (strcmp(hostname, "updates.cdn-apple.com") == 0) {
            hostname = "17.253.39.134";
        } else if (strcmp(hostname, "api.ipsw.me") == 0) {
            hostname = "104.26.9.156";
        }
    }
    return getaddrinfo(hostname, servname, hints, res);
}
DYLD_INTERPOSE(my_getaddrinfo, getaddrinfo)

#define MAX_TAP_SLOTS 32
#define MAX_TSS_BUF   (1024 * 1024)

typedef size_t (*curl_write_fn_t)(char *, size_t, size_t, void *);

struct tss_tap_slot {
    CURL *handle;
    curl_write_fn_t orig_fn;
    void *orig_ud;
    int is_tss;
    char *buf;
    size_t len;
    size_t cap;
};

static pthread_mutex_t g_tap_mu = PTHREAD_MUTEX_INITIALIZER;
static struct tss_tap_slot g_slots[MAX_TAP_SLOTS];
static int g_captured = 0;

static const char *get_hash_out_path(void) {
    const char *p = getenv("YIGITZRA1N_TSS_HASH_OUT");
    return (p && p[0]) ? p : NULL;
}

static struct tss_tap_slot *find_or_alloc_slot_locked(CURL *h, int create) {
    struct tss_tap_slot *free_slot = NULL;
    for (int i = 0; i < MAX_TAP_SLOTS; i++) {
        if (g_slots[i].handle == h) {
            return &g_slots[i];
        }
        if (!free_slot && g_slots[i].handle == NULL) {
            free_slot = &g_slots[i];
        }
    }
    if (create && free_slot) {
        memset(free_slot, 0, sizeof(*free_slot));
        free_slot->handle = h;
        return free_slot;
    }
    return NULL;
}

static int b64_val(unsigned char c) {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
}

static size_t decode_base64(const char *src, size_t src_len, uint8_t *dst, size_t dst_cap) {
    uint32_t acc = 0;
    int bits = 0;
    size_t out = 0;
    for (size_t i = 0; i < src_len; i++) {
        unsigned char c = (unsigned char)src[i];
        if (c == '=') break;
        int v = b64_val(c);
        if (v < 0) continue;
        acc = (acc << 6) | (uint32_t)v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            if (out < dst_cap) {
                dst[out++] = (uint8_t)((acc >> bits) & 0xffu);
            }
        }
    }
    return out;
}

static void maybe_capture_ap_img4_ticket(const char *buf, size_t len) {
    const char *out_path = get_hash_out_path();
    if (!out_path || !buf || len < 64) return;

    const char *key = "<key>ApImg4Ticket</key>";
    const char *pos = strstr(buf, key);
    if (!pos) return;
    const char *dstart = strstr(pos + strlen(key), "<data>");
    if (!dstart) return;
    dstart += 6;
    const char *dend = strstr(dstart, "</data>");
    if (!dend || dend <= dstart) return;

    size_t b64_len = (size_t)(dend - dstart);
    size_t max_raw = (b64_len * 3) / 4 + 4;
    uint8_t *raw = (uint8_t *)malloc(max_raw);
    if (!raw) return;

    size_t raw_len = decode_base64(dstart, b64_len, raw, max_raw);
    if (raw_len >= 64) {
        unsigned char sha1[CC_SHA1_DIGEST_LENGTH];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        CC_SHA1(raw, (CC_LONG)raw_len, sha1);
#pragma clang diagnostic pop
        FILE *fp = fopen(out_path, "w");
        if (fp) {
            for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) {
                fprintf(fp, "%02X", sha1[i]);
            }
            fprintf(fp, "\n");
            fclose(fp);
            g_captured = 1;
        }
    }
    free(raw);
}

static size_t tss_tap_write_cb(char *ptr, size_t size, size_t nmemb, void *userdata) {
    struct tss_tap_slot *slot = (struct tss_tap_slot *)userdata;
    size_t total = size * nmemb;
    curl_write_fn_t orig_fn = NULL;
    void *orig_ud = NULL;

    pthread_mutex_lock(&g_tap_mu);
    if (slot) {
        orig_fn = slot->orig_fn;
        orig_ud = slot->orig_ud;
        if (slot->is_tss && !g_captured && total > 0 && slot->len + total + 1 <= MAX_TSS_BUF) {
            if (slot->len + total + 1 > slot->cap) {
                size_t new_cap = slot->cap ? slot->cap * 2 : 32768;
                while (new_cap < slot->len + total + 1) new_cap *= 2;
                if (new_cap > MAX_TSS_BUF) new_cap = MAX_TSS_BUF;
                char *nb = (char *)realloc(slot->buf, new_cap);
                if (nb) {
                    slot->buf = nb;
                    slot->cap = new_cap;
                }
            }
            if (slot->buf && slot->len + total + 1 <= slot->cap) {
                memcpy(slot->buf + slot->len, ptr, total);
                slot->len += total;
                slot->buf[slot->len] = '\0';
            }
        }
    }
    pthread_mutex_unlock(&g_tap_mu);

    if (orig_fn) {
        return orig_fn(ptr, size, nmemb, orig_ud);
    }
    return fwrite(ptr, size, nmemb, orig_ud ? (FILE *)orig_ud : stdout);
}

CURLcode my_curl_easy_setopt(CURL *handle, CURLoption option, ...) {
    va_list ap;
    va_start(ap, option);
    uintptr_t arg = va_arg(ap, uintptr_t);
    va_end(ap);

    if (get_hash_out_path() && handle) {
        if (option == CURLOPT_URL) {
            const char *url = (const char *)arg;
            pthread_mutex_lock(&g_tap_mu);
            struct tss_tap_slot *slot = find_or_alloc_slot_locked(handle, 1);
            if (slot) {
                slot->is_tss = (url && strstr(url, "TSS/controller") != NULL) ? 1 : 0;
                slot->len = 0;
            }
            pthread_mutex_unlock(&g_tap_mu);
            return curl_easy_setopt(handle, option, arg);
        }
        if (option == CURLOPT_WRITEFUNCTION) {
            pthread_mutex_lock(&g_tap_mu);
            struct tss_tap_slot *slot = find_or_alloc_slot_locked(handle, 1);
            if (slot) {
                slot->orig_fn = (curl_write_fn_t)arg;
            }
            pthread_mutex_unlock(&g_tap_mu);
            if (slot) {
                CURLcode rc1 = curl_easy_setopt(handle, CURLOPT_WRITEFUNCTION, tss_tap_write_cb);
                curl_easy_setopt(handle, CURLOPT_WRITEDATA, slot);
                return rc1;
            }
        }
        if (option == CURLOPT_WRITEDATA) {
            pthread_mutex_lock(&g_tap_mu);
            struct tss_tap_slot *slot = find_or_alloc_slot_locked(handle, 1);
            if (slot) {
                slot->orig_ud = (void *)arg;
            }
            pthread_mutex_unlock(&g_tap_mu);
            if (slot) {
                curl_easy_setopt(handle, CURLOPT_WRITEFUNCTION, tss_tap_write_cb);
                return curl_easy_setopt(handle, CURLOPT_WRITEDATA, slot);
            }
        }
    }
    return curl_easy_setopt(handle, option, arg);
}
DYLD_INTERPOSE(my_curl_easy_setopt, curl_easy_setopt)

CURLcode my_curl_easy_perform(CURL *handle) {
    CURLcode rc = curl_easy_perform(handle);
    if (rc == CURLE_OK && get_hash_out_path() && handle) {
        pthread_mutex_lock(&g_tap_mu);
        struct tss_tap_slot *slot = find_or_alloc_slot_locked(handle, 0);
        if (slot) {
            if (slot->is_tss && !g_captured && slot->buf && slot->len > 0) {
                maybe_capture_ap_img4_ticket(slot->buf, slot->len);
            }
            slot->len = 0;
        }
        pthread_mutex_unlock(&g_tap_mu);
    }
    return rc;
}
DYLD_INTERPOSE(my_curl_easy_perform, curl_easy_perform)

void my_curl_easy_cleanup(CURL *handle) {
    if (handle) {
        pthread_mutex_lock(&g_tap_mu);
        struct tss_tap_slot *slot = find_or_alloc_slot_locked(handle, 0);
        if (slot) {
            free(slot->buf);
            memset(slot, 0, sizeof(*slot));
        }
        pthread_mutex_unlock(&g_tap_mu);
    }
    curl_easy_cleanup(handle);
}
DYLD_INTERPOSE(my_curl_easy_cleanup, curl_easy_cleanup)
