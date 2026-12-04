/*
 * iBootpatch2 (-R / -F rootfs/bootmode patcher for yigitzra1n)
 * Derived from dora2ios / palera1n ibootpatch2 offsetfinder.
 */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "offsetfinder.h"

#define LOG(x, ...) printf("[LOG] " x "\n", ##__VA_ARGS__)
#define ERR(x, ...) printf("[ERR] " x "\n", ##__VA_ARGS__)

#define INSN_MOV_X0_0 0xd2800000U
#define INSN_RET      0xd65f03c0U
#define INSN_NOP      0xd503201fU

unsigned int tram_bin_len = 0;
unsigned int a10_a11rxw_bin_len = 0;
unsigned int go_cmd_hook_bin_len = 0;

static int open_file(const char *file, size_t *sz, unsigned char **buf) {
    FILE *fd = fopen(file, "rb");
    if (!fd) {
        ERR("error opening %s", file);
        return -1;
    }
    fseek(fd, 0, SEEK_END);
    *sz = (size_t)ftell(fd);
    fseek(fd, 0, SEEK_SET);
    *buf = malloc(*sz);
    if (!*buf) {
        ERR("error allocating file buffer");
        fclose(fd);
        return -1;
    }
    if (fread(*buf, 1, *sz, fd) != *sz) {
        ERR("error reading %s", file);
        free(*buf);
        *buf = NULL;
        fclose(fd);
        return -1;
    }
    fclose(fd);
    return 0;
}

static void usage(const char *path) {
    printf("Usage: %s -i <in> -o <out> [-R] [-F]\n", path);
    printf("  -R  Patch check_bootmode and bypass system-volume-auth-blob check\n");
    printf("  -F  Patch kernelcache/AVE/devicetree paths for dualboot/fakefs\n");
}

int main(int argc, char **argv) {
    const char *infile = NULL;
    const char *outfile = NULL;
    int ra1n = 0;
    int dual = 0;
    int opt;

    while ((opt = getopt(argc, argv, "i:o:RFh")) != -1) {
        switch (opt) {
        case 'i':
            infile = optarg;
            break;
        case 'o':
            outfile = optarg;
            break;
        case 'R':
            ra1n = 1;
            break;
        case 'F':
            dual = 1;
            break;
        default:
            usage(argv[0]);
            return opt == 'h' ? 0 : 1;
        }
    }

    if (!infile || !outfile) {
        usage(argv[0]);
        return 1;
    }

    size_t sz = 0;
    unsigned char *buf = NULL;
    if (open_file(infile, &sz, &buf) != 0) {
        return -1;
    }

    if (sz < 0x310) {
        ERR("input iBoot too small");
        free(buf);
        return -1;
    }

    uint64_t region = *(uint64_t *)(buf + 0x300);
    if (!region) {
        ERR("invalid iBoot base address");
        free(buf);
        return -1;
    }
    LOG("%016llx[%016llx]: iBoot base", (unsigned long long)region, 0x300ULL);

    uint64_t bootmode = find_check_bootmode(region, buf, sz);
    if (!bootmode) {
        ERR("Failed to find check_bootmode");
        free(buf);
        return -1;
    }
    LOG("%016llx[%016llx]: check_bootmode", (unsigned long long)(region + bootmode), (unsigned long long)bootmode);

    uint64_t auth_blob = find_system_volume_auth_blob(region, buf, sz);
    uint64_t kc = find_kc(region, buf, sz);
    uint64_t dtre = find_dtre(region, buf, sz);
    uint64_t avef = find_avef(region, buf, sz);

    if (ra1n) {
        if (!auth_blob) {
            ERR("Failed to find system-volume-auth-blob");
            free(buf);
            return -1;
        }
        LOG("%016llx[%016llx]: system-volume-auth-blob", (unsigned long long)(region + auth_blob), (unsigned long long)auth_blob);
    }

    if (!ra1n || dual) {
        if (!kc || !dtre || !avef) {
            ERR("Failed to find kc/dtre/avef strings");
            free(buf);
            return -1;
        }
        LOG("%016llx[%016llx]: kc", (unsigned long long)(region + kc), (unsigned long long)kc);
        LOG("%016llx[%016llx]: dtre", (unsigned long long)(region + dtre), (unsigned long long)dtre);
        LOG("%016llx[%016llx]: avef", (unsigned long long)(region + avef), (unsigned long long)avef);
    }

    *(uint32_t *)(buf + bootmode) = INSN_MOV_X0_0;
    *(uint32_t *)(buf + bootmode + 4) = INSN_RET;
    LOG("Patched check_bootmode -> MOV X0, #0; RET");

    if (ra1n) {
        *(uint32_t *)(buf + auth_blob) = INSN_NOP;
        *(uint32_t *)(buf + auth_blob + 4) = INSN_NOP;
        LOG("Patched system-volume-auth-blob -> NOP; NOP");
    }

    if (!ra1n || dual) {
        buf[kc] = 'd';
        LOG("kernelcache -> kernelcachd");
        buf[avef] = 'E';
        buf[avef + 2] = 'A';
        LOG("AVE.img4 -> EVA.img4");
        buf[dtre + 0x22] = 'd';
        LOG("devicetree.img4 -> devicetred.img4");
    }

    FILE *out = fopen(outfile, "wb");
    if (!out) {
        ERR("error opening output %s", outfile);
        free(buf);
        return -1;
    }
    LOG("writing %s...", outfile);
    if (fwrite(buf, 1, sz, out) != sz || fclose(out) != 0) {
        ERR("error writing output %s", outfile);
        free(buf);
        return -1;
    }
    free(buf);
    return 0;
}
