#include <stdint.h>
#include <stddef.h>
#include "../../../../src/bootlogo_data.h"

struct pongo_boot_video {
    uint64_t v_baseAddr;
    uint64_t v_display;
    uint64_t v_rowBytes;
    uint64_t v_width;
    uint64_t v_height;
    uint64_t v_depth;
};

struct pongo_boot_args {
    uint16_t Revision;
    uint16_t Version;
    uint32_t _pad;
    uint64_t virtBase;
    uint64_t physBase;
    uint64_t memSize;
    uint64_t topOfKernelData;
    struct pongo_boot_video Video;
};

extern uint32_t *gFramebuffer;
extern uint32_t gWidth;
extern uint32_t gHeight;
extern uint32_t gRowPixels;
extern struct pongo_boot_args *gBootArgs;
extern void cache_clean_and_invalidate(void *address, size_t size);
extern void command_register(const char *name, const char *desc, void (*cb)(const char *cmd, char *args));

struct pongo_exports {
    const char *name;
    void *value;
};

char *module_name = "yigitzra1n_a10_bootlogo";
struct pongo_exports exported_symbols[1];

static uint8_t g_logo_buf[BOOTLOGO_W * BOOTLOGO_H];
static int g_logo_decoded = 0;

static void decode_logo_once(void) {
    if (g_logo_decoded) return;
    size_t total = (size_t)BOOTLOGO_W * (size_t)BOOTLOGO_H;
    size_t pos = 0;
    for (uint32_t i = 0; i + 1u < BOOTLOGO_RLE_LEN && pos < total; i += 2u) {
        uint32_t count = g_bootlogo_rle[i];
        uint8_t luma = g_bootlogo_rle[i + 1u];
        while (count-- && pos < total) {
            g_logo_buf[pos++] = luma;
        }
    }
    while (pos < total) g_logo_buf[pos++] = 0u;
    g_logo_decoded = 1;
}

static void draw_a10_bootlogo(void) {
    if (!gFramebuffer || !gWidth || !gHeight) return;

    uint32_t stride = gRowPixels;
    if (gBootArgs && gBootArgs->Video.v_rowBytes >= (uint64_t)gWidth * 4u) {
        uint32_t vb_stride = (uint32_t)(gBootArgs->Video.v_rowBytes / 4u);
        if (vb_stride > stride) stride = vb_stride;
    }
    if (stride < gWidth) stride = gWidth;

    uint64_t depth = gBootArgs ? (gBootArgs->Video.v_depth & 0xFFu) : 32u;
    int is_30bit = (depth == 30u);

    size_t fb_pixels = (size_t)stride * (size_t)gHeight;
    for (size_t i = 0; i < fb_pixels; i++) {
        gFramebuffer[i] = 0u;
    }

    decode_logo_once();

    uint32_t dst_w = (uint32_t)(((uint64_t)BOOTLOGO_W * (uint64_t)gWidth + 375u) / 750u);
    uint32_t dst_h = (uint32_t)(((uint64_t)BOOTLOGO_H * (uint64_t)gWidth + 375u) / 750u);
    if (dst_w == 0u) dst_w = BOOTLOGO_W;
    if (dst_h == 0u) dst_h = BOOTLOGO_H;
    if (dst_w > gWidth) {
        dst_h = (uint32_t)(((uint64_t)dst_h * (uint64_t)gWidth) / (uint64_t)dst_w);
        dst_w = gWidth;
    }
    if (dst_h > gHeight) {
        dst_w = (uint32_t)(((uint64_t)dst_w * (uint64_t)gHeight) / (uint64_t)dst_h);
        dst_h = gHeight;
    }

    uint32_t ox = (gWidth > dst_w) ? ((gWidth - dst_w) / 2u) : 0u;
    uint32_t oy = (gHeight > dst_h) ? ((gHeight - dst_h) / 2u) : 0u;

    for (uint32_t dy = 0; dy < dst_h; dy++) {
        uint64_t sy_fp = (dst_h > 1u)
            ? (((uint64_t)dy * (uint64_t)(BOOTLOGO_H - 1u) * 256u) / (uint64_t)(dst_h - 1u))
            : 0u;
        uint32_t sy0 = (uint32_t)(sy_fp >> 8);
        uint32_t sy1 = (sy0 + 1u < BOOTLOGO_H) ? (sy0 + 1u) : sy0;
        uint32_t wy = (uint32_t)(sy_fp & 255u);
        uint32_t iwy = 256u - wy;

        size_t row_off = (size_t)(oy + dy) * (size_t)stride + (size_t)ox;
        const uint8_t *r0 = g_logo_buf + (size_t)sy0 * (size_t)BOOTLOGO_W;
        const uint8_t *r1 = g_logo_buf + (size_t)sy1 * (size_t)BOOTLOGO_W;

        for (uint32_t dx = 0; dx < dst_w; dx++) {
            uint64_t sx_fp = (dst_w > 1u)
                ? (((uint64_t)dx * (uint64_t)(BOOTLOGO_W - 1u) * 256u) / (uint64_t)(dst_w - 1u))
                : 0u;
            uint32_t sx0 = (uint32_t)(sx_fp >> 8);
            uint32_t sx1 = (sx0 + 1u < BOOTLOGO_W) ? (sx0 + 1u) : sx0;
            uint32_t wx = (uint32_t)(sx_fp & 255u);
            uint32_t iwx = 256u - wx;

            uint32_t v00 = r0[sx0];
            uint32_t v01 = r0[sx1];
            uint32_t v10 = r1[sx0];
            uint32_t v11 = r1[sx1];
            uint32_t top = (v00 * iwx + v01 * wx + 128u) >> 8;
            uint32_t bot = (v10 * iwx + v11 * wx + 128u) >> 8;
            uint32_t luma = (top * iwy + bot * wy + 128u) >> 8;

            if (luma) {
                uint32_t pix;
                if (is_30bit) {
                    uint32_t c10 = (luma << 2) | (luma >> 6);
                    pix = (c10 << 20) | (c10 << 10) | c10;
                } else {
                    pix = 0xFF000000u | (luma << 16) | (luma << 8) | luma;
                }
                gFramebuffer[row_off + dx] = pix;
            }
        }
    }

    cache_clean_and_invalidate(gFramebuffer, fb_pixels * 4u);
}

static void cmd_bootlogo(const char *cmd, char *args) {
    (void)cmd;
    (void)args;
    draw_a10_bootlogo();
}

void module_entry(void) {
    command_register("bootlogo", "Draw yigitzra1n A10 framebuffer boot logo", cmd_bootlogo);
    draw_a10_bootlogo();
}
