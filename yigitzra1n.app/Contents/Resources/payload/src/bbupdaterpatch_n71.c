
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define N(a) (sizeof(a) / sizeof((a)[0]))

typedef struct {
    uint32_t v, m;
} Word;

typedef struct {
    uint64_t va, off, size;
} Region;

static unsigned char *b;
static size_t size;

static void die(const char *s) {
    fprintf(stderr, "bbupdaterpatch_n71: %s\n", s);
    exit(1);
}

static int fits(uint64_t o, uint64_t n) {
    return o <= size && n <= size - o;
}

static uint32_t u32(size_t p) {
    if (!fits(p, 4)) die("truncated field");
    return (uint32_t)b[p] | ((uint32_t)b[p + 1] << 8) | ((uint32_t)b[p + 2] << 16) | ((uint32_t)b[p + 3] << 24);
}

static uint64_t u64(size_t p) {
    return u32(p) | ((uint64_t)u32(p + 4) << 32);
}

static void put32(size_t p, uint32_t v) {
    if (!fits(p, 4)) die("write outside file");
    for (unsigned i = 0; i < 4; i++) b[p + i] = (unsigned char)(v >> (8 * i));
}

static int nameis(size_t p, const char *s) {
    return !strncmp((char *)b + p, s, 16);
}

static uint64_t va_of(Region r, size_t off) {
    if (off < r.off || off - r.off >= r.size) die("address outside region");
    return r.va + off - r.off;
}

static size_t fileoff_of(Region r, uint64_t a) {
    if (a < r.va || a - r.va >= r.size) die("target outside executable section");
    return (size_t)(r.off + a - r.va);
}

static size_t match_sig(Region r, const Word *sig, size_t n, const char *label) {
    size_t hits = 0, result = 0;
    if (n > r.size / 4) die("section too small");
    for (size_t i = 0; i <= r.size - n * 4; i += 4) {
        size_t j = 0;
        for (; j < n; j++) {
            if ((u32((size_t)r.off + i + j * 4) & sig[j].m) != sig[j].v) break;
        }
        if (j == n) {
            hits++;
            result = (size_t)r.off + i;
        }
    }
    if (hits != 1) {
        fprintf(stderr, "bbupdaterpatch_n71: %s: expected 1 match, found %zu\n", label, hits);
        exit(1);
    }
    return result;
}

#define W(x) {x, 0xffffffffu}
#define PAGE(r) {0x90000000u | (r), 0x9f00001fu}
#define STR_WZR_X9 {0xb900013fu, 0xffc003ffu}
#define STR_WZR_X8 {0xb900011fu, 0xffc003ffu}
#define STR_W9_X8  {0xb9000109u, 0xffc003ffu}

static const Word fallback_sig[] = {
    W(0xf94001cb), W(0xf85983ac), W(0xeb0c017f), {0x54000001u, 0xff00001fu},
    W(0x7100153f), {0x54000000u, 0xff00001fu}, W(0x7100155f), {0x54000000u, 0xff00001fu},
    W(0x6b09015f), {0x54000000u, 0xff00001fu}, {0x3400000au, 0xff00001fu}, {0x34000009u, 0xff00001fu},
    PAGE(9), STR_WZR_X9, PAGE(9), STR_WZR_X9, PAGE(9), STR_WZR_X9, STR_WZR_X8,
    {0x14000000u, 0xfc000000u}
};

static const Word j128_sig[] = {
    PAGE(8), W(0x528004c9u), STR_W9_X8,
    PAGE(8), W(0x52800049u), {0x14000000u, 0xfc000000u}
};

static int64_t signed_bits(uint64_t v, unsigned n) {
    uint64_t sign = UINT64_C(1) << (n - 1);
    return (v & sign) ? (int64_t)v - (INT64_C(1) << n) : (int64_t)v;
}

static uint64_t branch_target(uint32_t ins, uint64_t pc, unsigned bits, unsigned shift) {
    return pc + (uint64_t)(signed_bits((ins >> shift) & ((UINT64_C(1) << bits) - 1), bits) * 4);
}

static uint64_t page_target(uint32_t w, uint64_t pc) {
    return (pc & ~UINT64_C(4095)) + (uint64_t)(signed_bits(((w >> 5) & 0x7ffff) * 4 + ((w >> 29) & 3), 21) * 4096);
}

static uint32_t page_ins(unsigned reg, uint64_t pc, uint64_t target) {
    int64_t delta = (int64_t)(target & ~UINT64_C(4095)) - (int64_t)(pc & ~UINT64_C(4095));
    int64_t pages = delta / 4096;
    if (pages < -(INT64_C(1) << 20) || pages >= (INT64_C(1) << 20)) die("ADRP out of range");
    uint32_t imm = (uint32_t)pages & 0x1fffff;
    return 0x90000000u | ((imm & 3) << 29) | ((imm >> 2) << 5) | reg;
}

static uint32_t jump(uint64_t from, uint64_t to, int cond) {
    int64_t delta = (int64_t)to - (int64_t)from;
    unsigned bits = cond < 0 ? 26 : 19;
    if (delta % 4 || delta / 4 < -(INT64_C(1) << (bits - 1)) || delta / 4 >= (INT64_C(1) << (bits - 1))) {
        die("branch out of range");
    }
    uint32_t imm = (uint32_t)(delta / 4) & ((1u << bits) - 1);
    return cond < 0 ? (0x14000000u | imm) : (0x54000000u | (imm << 5) | (unsigned)cond);
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s <input libTelephonyUtilDynamic.dylib> <output dylib>\n", argv[0]);
        return 2;
    }
    FILE *in = fopen(argv[1], "rb");
    if (!in) {
        perror("bbupdaterpatch_n71: open input");
        return 1;
    }
    struct stat st;
    if (fstat(fileno(in), &st) || !S_ISREG(st.st_mode) || st.st_size < 32) die("bad input file");
    size = (size_t)st.st_size;
    b = malloc(size);
    if (!b) die("out of memory");
    if (fread(b, 1, size, in) != size) die("read failed");
    fclose(in);

    if (u32(0) != 0xfeedfacf || u32(4) != 0x0100000c || u32(12) != 6) die("expected thin ARM64 Mach-O dylib");
    uint32_t nc = u32(16), nb = u32(20);
    if (nc > 4096 || !fits(32, nb)) die("invalid load commands");

    size_t end = 32 + (size_t)nb, p = 32, first = SIZE_MAX;
    Region text = {0}, code = {0};
    int idok = 0;
    for (uint32_t i = 0; i < nc; i++) {
        if (p > end || end - p < 8) die("truncated load command");
        uint32_t cmd = u32(p), sz = u32(p + 4);
        if (sz < 8 || (sz & 7) || sz > end - p) die("invalid load command length");
        if (cmd == 0xd) {
            uint32_t n = u32(p + 8);
            if (n < 24 || n >= sz || !memchr(b + p + n, 0, sz - n)) die("bad dylib ID");
            if (strcmp((char *)b + p + n, "/usr/lib/libTelephonyUtilDynamic.dylib") != 0) {
                die("wrong dylib ID");
            }
            idok++;
        } else if (cmd == 0x19) {
            Region r = {u64(p + 24), u64(p + 40), u64(p + 48)};
            if (nameis(p + 8, "__TEXT")) {
                text = r;
                for (uint32_t j = 0; j < u32(p + 64); j++) {
                    size_t q = p + 72 + (size_t)j * 80;
                    Region s = {u64(q + 32), u32(q + 48), u64(q + 40)};
                    if (!s.size) continue;
                    if (s.off < first) first = (size_t)s.off;
                    if (nameis(q, "__text")) code = s;
                }
            }
        }
        p += sz;
    }
    if (p != end || idok != 1 || !text.size || !code.size) die("unsupported Mach-O layout");

    size_t f = match_sig(code, fallback_sig, N(fallback_sig), "unknown-model fallback");
    size_t prof = match_sig(code, j128_sig, N(j128_sig), "J128AP Mav13 PCIe profile");
    size_t site = f + 12 * 4;

    if (branch_target(u32(f + 12), va_of(code, f + 12), 19, 5) != va_of(code, site)) {
        die("fallback comparison target mismatch");
    }

    uint64_t shared_rv = branch_target(u32(prof + 20), va_of(code, prof + 20), 26, 0);
    size_t shared_fo = fileoff_of(code, shared_rv);
    if ((u32(shared_fo) & 0xffc003ffu) != 0xb9000109u || u32(shared_fo + 8) != 0x52800029u) {
        die("J128AP shared radio/vendor tail mismatch");
    }

    uint64_t globals = page_target(u32(site), va_of(code, site));
    size_t refs[] = {site + 8, site + 16, prof, prof + 12, shared_fo + 4};
    for (size_t i = 0; i < N(refs); i++) {
        if (page_target(u32(refs[i]), va_of(code, refs[i])) != globals) die("profile globals mismatch");
    }

    enum { WORDS = 12 };
    size_t cave = 0, run = 0;
    for (size_t q = (end + 3) & ~(size_t)3; q + 4 <= first; q += 4) {
        if (u32(q) == 0) run++;
        else run = 0;
        if (run == WORDS) {
            cave = q + 4 - WORDS * 4;
            break;
        }
    }
    if (!cave) die("no 48-byte zero executable header padding");

    uint64_t cv = va_of(text, cave), sv = va_of(code, site), pv = va_of(code, prof);
    uint32_t stub[WORDS] = {
        0xb94009c9u,
        0x7100093fu,
        0,
        0xd28008e9u,
        0xf2c009c9u,
        0xeb09017fu,
        0,
        0xf2cda9c9u,
        0xeb09017fu,
        0,
        0,
        0
    };
    stub[2] = jump(cv + 8, cv + 40, 1);
    stub[6] = jump(cv + 24, pv, 0);
    stub[9] = jump(cv + 36, pv, 0);
    stub[10] = page_ins(9, cv + 40, globals);
    stub[11] = jump(cv + 44, sv + 4, -1);

    for (size_t i = 0; i < WORDS; i++) put32(cave + i * 4, stub[i]);
    put32(site, jump(sv, cv, -1));

    FILE *out = fopen(argv[2], "wb");
    if (!out) {
        perror("bbupdaterpatch_n71: open output");
        return 1;
    }
    if (fwrite(b, 1, size, out) != size || fclose(out) != 0) die("write failed");
    free(b);
    printf("[+] Patched RamDisk libTelephonyUtilDynamic.dylib: N71AP/N71mAP -> J128AP (product=38, radio=2/Mav13, vendor=1) [site=+0x%zx, stub=+0x%zx, j128=+0x%zx]\n",
           site, cave, prof);
    return 0;
}
