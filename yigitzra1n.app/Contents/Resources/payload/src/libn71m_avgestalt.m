#import <CoreFoundation/CoreFoundation.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSValue.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdint.h>
#include <stdio.h>

static BOOL yg_cam_retNO(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return NO;
}

static unsigned long yg_cam_portraitMask(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return 2UL;
}

static unsigned long yg_cam_portraitMask2(id self, SEL _cmd, long style, BOOL textAnalysis) {
    (void)self;
    (void)_cmd;
    (void)style;
    (void)textAnalysis;
    return 2UL;
}

static void yg_patch_camera_orientation(void) {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
    if (![bid isEqualToString:@"com.apple.camera"]) return;
    dlopen("/System/Library/PrivateFrameworks/CameraUI.framework/CameraUI", RTLD_LAZY);
    Class capCls = objc_getClass("CAMCaptureCapabilities");
    if (capCls) {
        Method m = class_getInstanceMethod(capCls, sel_registerName("isSplitScreenSupported"));
        if (m) method_setImplementation(m, (IMP)yg_cam_retNO);
    }
    Class vfCls = objc_getClass("CAMViewfinderViewController");
    if (vfCls) {
        Method m1 = class_getInstanceMethod(vfCls, sel_registerName("supportedInterfaceOrientations"));
        if (m1) method_setImplementation(m1, (IMP)yg_cam_portraitMask);
        Method m2 = class_getInstanceMethod(vfCls, sel_registerName("_supportedInterfaceOrientationsForLayoutStyle:wantsTextAnalysis:"));
        if (m2) method_setImplementation(m2, (IMP)yg_cam_portraitMask2);
    }
}

static uintptr_t decode_adrp(uintptr_t pc, uint32_t w) {
    int64_t imm = (((w >> 5) & 0x7ffff) << 2) | ((w >> 29) & 3);
    if (imm & (1 << 20)) imm -= (1 << 21);
    return (pc & ~0xfffULL) + (imm << 12);
}

static void **decode_adrp_str64(uintptr_t pc) {
    uint32_t w0 = *(uint32_t *)pc;
    uint32_t w1 = *(uint32_t *)(pc + 4);
    if ((w0 & 0x9f000000) != 0x90000000) return NULL;
    if ((w1 & 0xffc00000) != 0xf9000000) return NULL;
    int rd0 = w0 & 31;
    int rn1 = (w1 >> 5) & 31;
    if (rd0 != rn1) return NULL;
    uintptr_t page = decode_adrp(pc, w0);
    uint32_t imm = ((w1 >> 10) & 0xfff) * 8;
    return (void **)(page + imm);
}

__attribute__((constructor))
static void n71m_avgestalt_init(void) {
    @autoreleasepool {
        yg_patch_camera_orientation();
        void *avfc = dlopen("/System/Library/PrivateFrameworks/AVFCapture.framework/AVFCapture", RTLD_LAZY);
        if (!avfc) return;
        BOOL (*getBool)(CFStringRef) = (BOOL (*)(CFStringRef))dlsym(avfc, "AVGestaltGetBoolAnswer");
        if (!getBool) return;

        if (getBool(CFSTR("AVGQCameraCapability"))) {
            return;
        }

        uintptr_t fn = (uintptr_t)getBool;
        uint32_t w44 = *(uint32_t *)(fn + 0x44);
        uint32_t w48 = *(uint32_t *)(fn + 0x48);
        if ((w44 & 0x9f000000) != 0x90000000 || (w48 & 0xff800000) != 0x91000000) return;

        uintptr_t bpage = decode_adrp(fn + 0x44, w44);
        uintptr_t blk_addr = bpage + ((w48 >> 10) & 0xfff);
        struct blk { void *isa; int flags; int res; void *invoke; } *b = (struct blk *)blk_addr;
        if (!b || !b->invoke) return;

        uintptr_t inv = (uintptr_t)b->invoke;
        uint32_t blw = *(uint32_t *)(inv + 0x68);
        if ((blw & 0xfc000000) != 0x94000000) return;
        int64_t blim = blw & 0x3ffffff;
        if (blim & (1 << 25)) blim -= (1 << 26);
        uintptr_t helper = (inv + 0x68) + blim * 4;

        void **pBool = decode_adrp_str64(inv + 0x1c);
        void **pInt  = decode_adrp_str64(inv + 0x2c);
        void **pFlt  = decode_adrp_str64(inv + 0x3c);
        void **pStr  = decode_adrp_str64(inv + 0x4c);
        if (!pBool || !pInt || !pFlt || !pStr) return;
        if (!*pBool || !*pInt || !*pFlt || !*pStr) return;

        NSMutableDictionary *dBool = (__bridge NSMutableDictionary *)(*pBool);
        NSMutableDictionary *dInt  = (__bridge NSMutableDictionary *)(*pInt);
        NSMutableDictionary *dFlt  = (__bridge NSMutableDictionary *)(*pFlt);
        NSMutableDictionary *dStr  = (__bridge NSMutableDictionary *)(*pStr);

        void (*call_helper)(NSString *, NSMutableDictionary *, NSMutableDictionary *, NSMutableDictionary *, NSMutableDictionary *) =
            (void (*)(NSString *, NSMutableDictionary *, NSMutableDictionary *, NSMutableDictionary *, NSMutableDictionary *))helper;

        call_helper(@"D20", dBool, dInt, dFlt, dStr);

        dBool[@"AVGQDeviceSupportsP3ColorspaceVideoRecording"] = @NO;
        dBool[@"AVGQHEVCEncodingCapability"] = @NO;
        dBool[@"AVGQSphereCapability"] = @NO;

        dInt[@"AVGQRearFacingCameraVideoCapture4kMaxFPS"] = @30;
        dInt[@"AVGQRearFacingCameraHFRVideoCapture1080pMaxFPS"] = @120;
        dInt[@"AVGQRearFacingCameraHFRVideoCapture720pMaxFPS"] = @240;
        dInt[@"AVGQFrontFacingCameraVideoCapture1080pMaxFPS"] = @0;
        dInt[@"AVGQFrontFacingCameraVideoCapture720pMaxFPS"] = @30;
        dInt[@"AVGQRearFacingWideCameraFocalLengthIn35mm"] = @29;
    }
}
