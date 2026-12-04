#import <Foundation/NSObject.h>
#import <Foundation/NSObjCRuntime.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    NSUInteger width;
    NSUInteger height;
    NSUInteger depth;
} YZMTLSize;

static void (*g_orig_dispatchThreads)(id, SEL, YZMTLSize, YZMTLSize) = NULL;

static void yz_dispatchThreads(id self, SEL _cmd, YZMTLSize threadsPerGrid, YZMTLSize threadsPerThreadgroup) {
    (void)_cmd;
    NSUInteger tw = threadsPerThreadgroup.width ? threadsPerThreadgroup.width : 1;
    NSUInteger th = threadsPerThreadgroup.height ? threadsPerThreadgroup.height : 1;
    NSUInteger td = threadsPerThreadgroup.depth ? threadsPerThreadgroup.depth : 1;

    YZMTLSize groups;
    groups.width = threadsPerGrid.width ? ((threadsPerGrid.width + tw - 1) / tw) : 1;
    groups.height = threadsPerGrid.height ? ((threadsPerGrid.height + th - 1) / th) : 1;
    groups.depth = threadsPerGrid.depth ? ((threadsPerGrid.depth + td - 1) / td) : 1;

    ((void (*)(id, SEL, YZMTLSize, YZMTLSize))objc_msgSend)(
        self,
        sel_registerName("dispatchThreadgroups:threadsPerThreadgroup:"),
        groups,
        threadsPerThreadgroup);
}

static void patch_encoder_class(Class cls) {
    if (!cls) return;
    SEL sel = sel_registerName("dispatchThreads:threadsPerThreadgroup:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    IMP cur = method_getImplementation(m);
    if (cur == (IMP)yz_dispatchThreads) return;
    if (!g_orig_dispatchThreads) {
        g_orig_dispatchThreads = (void (*)(id, SEL, YZMTLSize, YZMTLSize))cur;
    }
    method_setImplementation(m, (IMP)yz_dispatchThreads);
}

__attribute__((constructor))
static void n71m_pridefix_init(void) {
    @autoreleasepool {
        void *mtl = dlopen("/System/Library/Frameworks/Metal.framework/Metal", RTLD_LAZY);
        if (!mtl) return;

        id (*createDev)(void) = (id (*)(void))dlsym(mtl, "MTLCreateSystemDefaultDevice");
        if (!createDev) return;

        id dev = createDev();
        if (!dev) return;

        BOOL supportsApple4 = ((BOOL (*)(id, SEL, NSInteger))objc_msgSend)(
            dev, sel_registerName("supportsFamily:"), (NSInteger)1004);
        if (supportsApple4) {
            ((void (*)(id, SEL))objc_msgSend)(dev, sel_registerName("release"));
            return;
        }

        id queue = ((id (*)(id, SEL))objc_msgSend)(dev, sel_registerName("newCommandQueue"));
        if (queue) {
            id cmdBuf = ((id (*)(id, SEL))objc_msgSend)(queue, sel_registerName("commandBuffer"));
            if (cmdBuf) {
                id enc = ((id (*)(id, SEL))objc_msgSend)(cmdBuf, sel_registerName("computeCommandEncoder"));
                if (enc) {
                    patch_encoder_class(object_getClass(enc));
                    ((void (*)(id, SEL))objc_msgSend)(enc, sel_registerName("endEncoding"));
                }
            }
            ((void (*)(id, SEL))objc_msgSend)(queue, sel_registerName("release"));
        }

        int ncls = objc_getClassList(NULL, 0);
        if (ncls > 0) {
            Class *classes = (Class *)malloc(sizeof(Class) * (size_t)ncls);
            if (classes) {
                ncls = objc_getClassList(classes, ncls);
                SEL dtSel = sel_registerName("dispatchThreads:threadsPerThreadgroup:");
                SEL dgSel = sel_registerName("dispatchThreadgroups:threadsPerThreadgroup:");
                for (int i = 0; i < ncls; i++) {
                    Class c = classes[i];
                    if (class_getInstanceMethod(c, dtSel) && class_getInstanceMethod(c, dgSel)) {
                        const char *name = class_getName(c);
                        if (name && (strstr(name, "Compute") != NULL || strstr(name, "MTL") != NULL || strstr(name, "AGX") != NULL)) {
                            patch_encoder_class(c);
                        }
                    }
                }
                free(classes);
            }
        }

        ((void (*)(id, SEL))objc_msgSend)(dev, sel_registerName("release"));
    }
}
