#import <Foundation/NSObject.h>
#import <Foundation/NSObjCRuntime.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdint.h>

static id yz_safe_initWithSensorType(id self, SEL _cmd, NSUInteger sensorType) {
    (void)_cmd;
    (void)sensorType;
    if (self) {
        ((void (*)(id, SEL))objc_msgSend)(self, sel_registerName("release"));
    }
    return nil;
}

__attribute__((constructor))
static void n71m_sirifix_init(void) {
    @autoreleasepool {

        if (objc_getClass("SRSensorWriter") != Nil) {
            return;
        }

        dlopen("/usr/lib/libAudioIssueDetector.dylib", RTLD_LAZY);
        Class cls = objc_getClass("ADAMSRSensorWriter");
        if (!cls) return;

        SEL sel = sel_registerName("initWithSensorType:");
        Method m = class_getInstanceMethod(cls, sel);
        if (!m) return;

        method_setImplementation(m, (IMP)yz_safe_initWithSensorType);
    }
}
