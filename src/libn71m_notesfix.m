#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSPathUtilities.h>
#include <objc/runtime.h>
#include <os/log.h>

static BOOL (*g_orig_createDir)(id, SEL, NSURL *, BOOL, NSDictionary *, NSError **) = NULL;

static BOOL yz_createDir(id self, SEL _cmd, NSURL *url, BOOL createIntermediates,
                         NSDictionary *attributes, NSError **error) {
    NSError *localErr = nil;
    BOOL ok = g_orig_createDir(self, _cmd, url, createIntermediates, attributes, &localErr);
    if (ok) {
        if (error) *error = localErr;
        return YES;
    }

    NSString *path = url.path ?: @"";
    if ([path containsString:@"coherence"] || [path containsString:@"Coherence"]) {
        os_log_error(OS_LOG_DEFAULT,
                     "[n71m_notesfix] createDirectoryAtURL FAILED url=%{public}@ err=%{public}@",
                     path, localErr);
        NSString *fallback = [NSTemporaryDirectory() stringByAppendingPathComponent:@"com.apple.coherence"];
        NSURL *fbURL = [NSURL fileURLWithPath:fallback isDirectory:YES];
        NSError *fbErr = nil;
        BOOL fbOK = g_orig_createDir(self, _cmd, fbURL, YES, nil, &fbErr);
        os_log_error(OS_LOG_DEFAULT,
                     "[n71m_notesfix] fallback=%{public}@ ok=%d err=%{public}@",
                     fallback, fbOK, fbErr);
        if (fbOK) {
            if (error) *error = nil;
            return YES;
        }
    }

    if (error) *error = localErr;
    return NO;
}

__attribute__((constructor))
static void n71m_notesfix_init(void) {
    @autoreleasepool {
        Class fmCls = objc_getClass("NSFileManager");
        if (!fmCls) return;
        SEL sel = sel_registerName("createDirectoryAtURL:withIntermediateDirectories:attributes:error:");
        Method m = class_getInstanceMethod(fmCls, sel);
        if (!m) return;
        g_orig_createDir = (BOOL (*)(id, SEL, NSURL *, BOOL, NSDictionary *, NSError **))method_getImplementation(m);
        method_setImplementation(m, (IMP)yz_createDir);
    }
}
