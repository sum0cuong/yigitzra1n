#import <CoreFoundation/CoreFoundation.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSError.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <stdint.h>

typedef void *YZCGImageRef;

static id (*g_orig_saveUIImage)(id, SEL, id, NSError **) = NULL;
static YZCGImageRef (*fn_CGImageRetain)(YZCGImageRef) = NULL;
static void (*fn_CGImageRelease)(YZCGImageRef) = NULL;

static BOOL yz_is_floating_snapshot_url(NSURL *url) {
    if (!url) return NO;
    NSString *name = [url lastPathComponent];
    if (!name) return NO;
    return [name containsString:@"floatingLayerOnly"] ||
           [name containsString:@"FLOATING_LAYER"];
}

static id yz_saveUIImage(id self, SEL _cmd, id uiImage, NSError **errorPtr) {
    if (uiImage) {
        NSURL *url = ((NSURL *(*)(id, SEL))objc_msgSend)(self, sel_registerName("url"));
        if (yz_is_floating_snapshot_url(url)) {
            YZCGImageRef cgImg = ((YZCGImageRef (*)(id, SEL))objc_msgSend)(uiImage, sel_registerName("CGImage"));
            if (!cgImg) {
                id surf = ((id (*)(id, SEL))objc_msgSend)(uiImage, sel_registerName("ioSurface"));
                if (surf) {
                    id builder = ((id (*)(id, SEL))objc_msgSend)(surf, sel_registerName("CGImageBuilder"));
                    if (builder) {
                        ((id (*)(id, SEL, BOOL))objc_msgSend)(builder, sel_registerName("setOpaque:"), NO);
                        YZCGImageRef built = ((YZCGImageRef (*)(id, SEL))objc_msgSend)(builder, sel_registerName("buildCGImage"));
                        if (built) {
                            if (fn_CGImageRetain) fn_CGImageRetain(built);
                            id res = ((id (*)(id, SEL, YZCGImageRef, NSError **))objc_msgSend)(
                                self, sel_registerName("saveImage:error:"), built, errorPtr);
                            if (fn_CGImageRelease) fn_CGImageRelease(built);
                            return res;
                        }
                    }
                }
            }
        }
    }
    return g_orig_saveUIImage(self, _cmd, uiImage, errorPtr);
}

__attribute__((constructor))
static void n71m_posterfix_init(void) {
    @autoreleasepool {
        void *cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY);
        if (cg) {
            fn_CGImageRetain = (YZCGImageRef (*)(YZCGImageRef))dlsym(cg, "CGImageRetain");
            fn_CGImageRelease = (void (*)(YZCGImageRef))dlsym(cg, "CGImageRelease");
        }
        dlopen("/System/Library/PrivateFrameworks/PaperBoardUI.framework/PaperBoardUI", RTLD_LAZY);
        Class cls = objc_getClass("PBUIImageEncoder");
        if (!cls) return;
        Method m = class_getInstanceMethod(cls, sel_registerName("saveUIImage:error:"));
        if (!m) return;
        g_orig_saveUIImage = (id (*)(id, SEL, id, NSError **))method_getImplementation(m);
        if (g_orig_saveUIImage) {
            method_setImplementation(m, (IMP)yz_saveUIImage);
            os_log(OS_LOG_DEFAULT, "[yigitzra1n] PBUIImageEncoder floating-layer alpha fix active");
        }
    }
}
