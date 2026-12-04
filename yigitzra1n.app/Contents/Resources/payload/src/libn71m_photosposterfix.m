#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSFileManager.h>
#import <Foundation/NSJSONSerialization.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <os/log.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef const void *YZCFTypeRef;
typedef const void *YZCFStringRef;
typedef const void *YZCFURLRef;
typedef const void *YZCFDictionaryRef;
typedef const void *YZCFAllocatorRef;
typedef void *YZCGImageRef;
typedef void *YZCGColorSpaceRef;
typedef void *YZCGContextRef;
typedef void *YZCGImageSourceRef;
typedef void *YZCGImageDestinationRef;
typedef void *YZCVPixelBufferRef;
typedef int32_t YZCVReturn;

typedef struct {
    double x;
    double y;
} YZCGPoint;

typedef struct {
    double width;
    double height;
} YZCGSize;

typedef struct {
    YZCGPoint origin;
    YZCGSize size;
} YZCGRect;

static void (*fn_CFRelease)(YZCFTypeRef) = NULL;
static YZCFStringRef (*fn_CFStringCreateWithCString)(YZCFAllocatorRef, const char *, uint32_t) = NULL;

static size_t (*fn_CGImageGetWidth)(YZCGImageRef) = NULL;
static size_t (*fn_CGImageGetHeight)(YZCGImageRef) = NULL;
static uint32_t (*fn_CGImageGetAlphaInfo)(YZCGImageRef) = NULL;
static YZCGColorSpaceRef (*fn_CGImageGetColorSpace)(YZCGImageRef) = NULL;
static int32_t (*fn_CGColorSpaceGetModel)(YZCGColorSpaceRef) = NULL;
static YZCGColorSpaceRef (*fn_CGColorSpaceCreateDeviceRGB)(void) = NULL;
static YZCGColorSpaceRef (*fn_CGColorSpaceCreateDeviceGray)(void) = NULL;
static void (*fn_CGColorSpaceRelease)(YZCGColorSpaceRef) = NULL;
static YZCGContextRef (*fn_CGBitmapContextCreate)(void *, size_t, size_t, size_t, size_t, YZCGColorSpaceRef, uint32_t) = NULL;
static YZCGImageRef (*fn_CGBitmapContextCreateImage)(YZCGContextRef) = NULL;
static void (*fn_CGContextDrawImage)(YZCGContextRef, YZCGRect, YZCGImageRef) = NULL;
static void (*fn_CGContextRelease)(YZCGContextRef) = NULL;
static void (*fn_CGImageRelease)(YZCGImageRef) = NULL;
static int32_t (*fn_VTCreateCGImageFromCVPixelBuffer)(YZCVPixelBufferRef, YZCFDictionaryRef, YZCGImageRef *) = NULL;
static YZCFStringRef *sym_kCIContextUseSoftwareRenderer = NULL;

static YZCGImageDestinationRef (*fn_CGImageDestinationCreateWithURL)(YZCFURLRef, YZCFStringRef, size_t, YZCFDictionaryRef) = NULL;
static void (*fn_CGImageDestinationAddImage)(YZCGImageDestinationRef, YZCGImageRef, YZCFDictionaryRef) = NULL;
static bool (*fn_CGImageDestinationFinalize)(YZCGImageDestinationRef) = NULL;
static YZCGImageSourceRef (*fn_CGImageSourceCreateWithURL)(YZCFURLRef, YZCFDictionaryRef) = NULL;
static YZCGImageRef (*fn_CGImageSourceCreateImageAtIndex)(YZCGImageSourceRef, size_t, YZCFDictionaryRef) = NULL;
static YZCFStringRef *sym_kCGImageDestinationLossyCompressionQuality = NULL;

static YZCVReturn (*fn_CVPixelBufferCreate)(YZCFAllocatorRef, size_t, size_t, uint32_t, YZCFDictionaryRef, YZCVPixelBufferRef *) = NULL;
static YZCVReturn (*fn_CVPixelBufferLockBaseAddress)(YZCVPixelBufferRef, uint64_t) = NULL;
static YZCVReturn (*fn_CVPixelBufferUnlockBaseAddress)(YZCVPixelBufferRef, uint64_t) = NULL;
static void *(*fn_CVPixelBufferGetBaseAddress)(YZCVPixelBufferRef) = NULL;
static size_t (*fn_CVPixelBufferGetBytesPerRow)(YZCVPixelBufferRef) = NULL;
static size_t (*fn_CVPixelBufferGetWidth)(YZCVPixelBufferRef) = NULL;
static size_t (*fn_CVPixelBufferGetHeight)(YZCVPixelBufferRef) = NULL;
static uint32_t (*fn_CVPixelBufferGetPixelFormatType)(YZCVPixelBufferRef) = NULL;
static void (*fn_CVPixelBufferRelease)(YZCVPixelBufferRef) = NULL;
static YZCFStringRef *sym_kCVPixelBufferIOSurfacePropertiesKey = NULL;

static BOOL g_syms_ready = NO;

static BOOL (*g_orig_saveImage)(id, SEL, YZCGImageRef, NSURL *, NSError **) = NULL;
static BOOL (*g_orig_saveLayerStack)(id, SEL, id, NSURL *, NSUInteger, NSError **) = NULL;
static id (*g_orig_loadLayerStack)(id, SEL, NSURL *, NSUInteger, NSError **) = NULL;
static BOOL (*g_orig_writeImageBuffer)(id, SEL, id, NSURL *, NSError **) = NULL;
static id (*g_orig_readImageBuffer)(id, SEL, NSURL *, NSError **) = NULL;

static BOOL load_symbols(void) {
    if (g_syms_ready) return YES;
    void *cf = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD_LAZY);
    void *cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY);
    void *iio = dlopen("/System/Library/Frameworks/ImageIO.framework/ImageIO", RTLD_LAZY);
    void *cv = dlopen("/System/Library/Frameworks/CoreVideo.framework/CoreVideo", RTLD_LAZY);
    void *vt = dlopen("/System/Library/Frameworks/VideoToolbox.framework/VideoToolbox", RTLD_LAZY);
    void *ci = dlopen("/System/Library/Frameworks/CoreImage.framework/CoreImage", RTLD_LAZY);
    if (!cf || !cg || !iio || !cv) return NO;

    fn_CFRelease = dlsym(cf, "CFRelease");
    fn_CFStringCreateWithCString = dlsym(cf, "CFStringCreateWithCString");

    fn_CGImageGetWidth = dlsym(cg, "CGImageGetWidth");
    fn_CGImageGetHeight = dlsym(cg, "CGImageGetHeight");
    fn_CGImageGetAlphaInfo = dlsym(cg, "CGImageGetAlphaInfo");
    fn_CGImageGetColorSpace = dlsym(cg, "CGImageGetColorSpace");
    fn_CGColorSpaceGetModel = dlsym(cg, "CGColorSpaceGetModel");
    fn_CGColorSpaceCreateDeviceRGB = dlsym(cg, "CGColorSpaceCreateDeviceRGB");
    fn_CGColorSpaceCreateDeviceGray = dlsym(cg, "CGColorSpaceCreateDeviceGray");
    fn_CGColorSpaceRelease = dlsym(cg, "CGColorSpaceRelease");
    fn_CGBitmapContextCreate = dlsym(cg, "CGBitmapContextCreate");
    fn_CGBitmapContextCreateImage = dlsym(cg, "CGBitmapContextCreateImage");
    fn_CGContextDrawImage = dlsym(cg, "CGContextDrawImage");
    fn_CGContextRelease = dlsym(cg, "CGContextRelease");
    fn_CGImageRelease = dlsym(cg, "CGImageRelease");
    if (vt) fn_VTCreateCGImageFromCVPixelBuffer = dlsym(vt, "VTCreateCGImageFromCVPixelBuffer");
    if (ci) sym_kCIContextUseSoftwareRenderer = dlsym(ci, "kCIContextUseSoftwareRenderer");

    fn_CGImageDestinationCreateWithURL = dlsym(iio, "CGImageDestinationCreateWithURL");
    fn_CGImageDestinationAddImage = dlsym(iio, "CGImageDestinationAddImage");
    fn_CGImageDestinationFinalize = dlsym(iio, "CGImageDestinationFinalize");
    fn_CGImageSourceCreateWithURL = dlsym(iio, "CGImageSourceCreateWithURL");
    fn_CGImageSourceCreateImageAtIndex = dlsym(iio, "CGImageSourceCreateImageAtIndex");
    sym_kCGImageDestinationLossyCompressionQuality = dlsym(iio, "kCGImageDestinationLossyCompressionQuality");

    fn_CVPixelBufferCreate = dlsym(cv, "CVPixelBufferCreate");
    fn_CVPixelBufferLockBaseAddress = dlsym(cv, "CVPixelBufferLockBaseAddress");
    fn_CVPixelBufferUnlockBaseAddress = dlsym(cv, "CVPixelBufferUnlockBaseAddress");
    fn_CVPixelBufferGetBaseAddress = dlsym(cv, "CVPixelBufferGetBaseAddress");
    fn_CVPixelBufferGetBytesPerRow = dlsym(cv, "CVPixelBufferGetBytesPerRow");
    fn_CVPixelBufferGetWidth = dlsym(cv, "CVPixelBufferGetWidth");
    fn_CVPixelBufferGetHeight = dlsym(cv, "CVPixelBufferGetHeight");
    fn_CVPixelBufferGetPixelFormatType = dlsym(cv, "CVPixelBufferGetPixelFormatType");
    fn_CVPixelBufferRelease = dlsym(cv, "CVPixelBufferRelease");
    sym_kCVPixelBufferIOSurfacePropertiesKey = dlsym(cv, "kCVPixelBufferIOSurfacePropertiesKey");

    g_syms_ready = (fn_CFRelease && fn_CFStringCreateWithCString && fn_CGImageGetWidth && fn_CGImageGetHeight &&
                    fn_CGImageGetAlphaInfo && fn_CGColorSpaceCreateDeviceRGB && fn_CGColorSpaceCreateDeviceGray &&
                    fn_CGColorSpaceRelease && fn_CGBitmapContextCreate && fn_CGContextDrawImage &&
                    fn_CGContextRelease && fn_CGImageRelease && fn_CGImageDestinationCreateWithURL &&
                    fn_CGImageDestinationAddImage && fn_CGImageDestinationFinalize &&
                    fn_CGImageSourceCreateWithURL && fn_CGImageSourceCreateImageAtIndex &&
                    fn_CVPixelBufferCreate && fn_CVPixelBufferLockBaseAddress && fn_CVPixelBufferUnlockBaseAddress &&
                    fn_CVPixelBufferGetBaseAddress && fn_CVPixelBufferGetBytesPerRow &&
                    fn_CVPixelBufferGetWidth && fn_CVPixelBufferGetHeight &&
                    fn_CVPixelBufferGetPixelFormatType && fn_CVPixelBufferRelease);
    return g_syms_ready;
}

static BOOL image_has_alpha(YZCGImageRef img) {
    if (!img || !fn_CGImageGetAlphaInfo) return NO;
    uint32_t ai = fn_CGImageGetAlphaInfo(img);
    return (ai == 1 || ai == 2 || ai == 3 || ai == 4);
}

static BOOL write_cgimage_compat(YZCGImageRef img, NSURL *url, BOOL forcePNG) {
    if (!img || !url || !load_symbols()) return NO;
    BOOL usePNG = forcePNG || image_has_alpha(img);
    YZCFStringRef uti = fn_CFStringCreateWithCString(NULL, usePNG ? "public.png" : "public.jpeg", 0x08000100u);
    if (!uti) return NO;
    YZCGImageDestinationRef dst = fn_CGImageDestinationCreateWithURL((__bridge YZCFURLRef)url, uti, 1, NULL);
    fn_CFRelease(uti);
    if (!dst) return NO;
    NSDictionary *props = nil;
    if (!usePNG && sym_kCGImageDestinationLossyCompressionQuality && *sym_kCGImageDestinationLossyCompressionQuality) {
        NSString *qKey = (__bridge NSString *)(*sym_kCGImageDestinationLossyCompressionQuality);
        props = @{ qKey : @(0.92) };
    }
    fn_CGImageDestinationAddImage(dst, img, (__bridge YZCFDictionaryRef)props);
    bool ok = fn_CGImageDestinationFinalize(dst);
    fn_CFRelease(dst);
    return ok ? YES : NO;
}

static YZCGImageRef cgimage_from_pixelbuffer(YZCVPixelBufferRef pb) {
    if (!pb || !load_symbols()) return NULL;
    uint32_t fmt = fn_CVPixelBufferGetPixelFormatType(pb);
    if ((fmt == 0x42475241u || fmt == 0x4C303038u) && fn_CGBitmapContextCreateImage) {
        if (fn_CVPixelBufferLockBaseAddress(pb, 1) == 0) {
            void *base = fn_CVPixelBufferGetBaseAddress(pb);
            size_t w = fn_CVPixelBufferGetWidth(pb);
            size_t h = fn_CVPixelBufferGetHeight(pb);
            size_t bpr = fn_CVPixelBufferGetBytesPerRow(pb);
            YZCGImageRef direct = NULL;
            if (base && w > 0 && h > 0 && bpr > 0) {
                BOOL isMono = (fmt == 0x4C303038u);
                YZCGColorSpaceRef cs = isMono ? fn_CGColorSpaceCreateDeviceGray() : fn_CGColorSpaceCreateDeviceRGB();
                uint32_t bi = isMono ? 0u : (2u | (2u << 12));
                YZCGContextRef ctx = fn_CGBitmapContextCreate(base, w, h, 8, bpr, cs, bi);
                if (cs) fn_CGColorSpaceRelease(cs);
                if (ctx) {
                    direct = fn_CGBitmapContextCreateImage(ctx);
                    fn_CGContextRelease(ctx);
                }
            }
            fn_CVPixelBufferUnlockBaseAddress(pb, 1);
            if (direct) return direct;
        }
    }
    if (fn_VTCreateCGImageFromCVPixelBuffer) {
        YZCGImageRef vtImg = NULL;
        if (fn_VTCreateCGImageFromCVPixelBuffer(pb, NULL, &vtImg) == 0 && vtImg) {
            return vtImg;
        }
    }
    Class ciImageCls = objc_getClass("CIImage");
    Class ciCtxCls = objc_getClass("CIContext");
    if (!ciImageCls || !ciCtxCls) return NULL;
    id ciImg = ((id (*)(id, SEL, YZCVPixelBufferRef))objc_msgSend)(
        (id)ciImageCls, sel_registerName("imageWithCVPixelBuffer:"), pb);
    if (!ciImg) return NULL;
    YZCGRect ext = ((YZCGRect (*)(id, SEL))objc_msgSend)(ciImg, sel_registerName("extent"));
    if (ext.size.width <= 0.0 || ext.size.height <= 0.0) return NULL;
    NSDictionary *opts = nil;
    if (sym_kCIContextUseSoftwareRenderer && *sym_kCIContextUseSoftwareRenderer) {
        NSString *swKey = (__bridge NSString *)(*sym_kCIContextUseSoftwareRenderer);
        opts = @{ swKey : @YES };
    }
    id ciCtx = ((id (*)(id, SEL, id))objc_msgSend)(
        (id)ciCtxCls, sel_registerName("contextWithOptions:"), opts);
    if (!ciCtx) return NULL;
    return ((YZCGImageRef (*)(id, SEL, id, YZCGRect))objc_msgSend)(
        ciCtx, sel_registerName("createCGImage:fromRect:"), ciImg, ext);
}

static YZCVPixelBufferRef pixelbuffer_from_url(NSURL *url, BOOL preferMono) {
    if (!url || !load_symbols()) return NULL;
    YZCGImageSourceRef src = fn_CGImageSourceCreateWithURL((__bridge YZCFURLRef)url, NULL);
    if (!src) return NULL;
    YZCGImageRef cg = fn_CGImageSourceCreateImageAtIndex(src, 0, NULL);
    fn_CFRelease(src);
    if (!cg) return NULL;

    size_t w = fn_CGImageGetWidth(cg);
    size_t h = fn_CGImageGetHeight(cg);
    if (w == 0 || h == 0) {
        fn_CGImageRelease(cg);
        return NULL;
    }

    BOOL isMono = preferMono;
    if (!isMono && fn_CGImageGetColorSpace && fn_CGColorSpaceGetModel) {
        YZCGColorSpaceRef srcCS = fn_CGImageGetColorSpace(cg);
        if (srcCS && fn_CGColorSpaceGetModel(srcCS) == 0 && !image_has_alpha(cg)) {
            isMono = YES;
        }
    }

    NSDictionary *attrs = nil;
    if (sym_kCVPixelBufferIOSurfacePropertiesKey && *sym_kCVPixelBufferIOSurfacePropertiesKey) {
        NSString *ioKey = (__bridge NSString *)(*sym_kCVPixelBufferIOSurfacePropertiesKey);
        attrs = @{ ioKey : @{} };
    }
    uint32_t fmt = isMono ? 0x4C303038u : 0x42475241u;
    YZCVPixelBufferRef pb = NULL;
    YZCVReturn cr = attrs ? fn_CVPixelBufferCreate(NULL, w, h, fmt, (__bridge YZCFDictionaryRef)attrs, &pb) : -1;
    if (cr != 0 || !pb) {
        pb = NULL;
        cr = fn_CVPixelBufferCreate(NULL, w, h, fmt, NULL, &pb);
    }
    if (cr != 0 || !pb) {
        fn_CGImageRelease(cg);
        return NULL;
    }

    if (fn_CVPixelBufferLockBaseAddress(pb, 0) != 0) {
        fn_CVPixelBufferRelease(pb);
        fn_CGImageRelease(cg);
        return NULL;
    }

    void *base = fn_CVPixelBufferGetBaseAddress(pb);
    size_t bpr = fn_CVPixelBufferGetBytesPerRow(pb);
    YZCGColorSpaceRef cs = isMono ? fn_CGColorSpaceCreateDeviceGray() : fn_CGColorSpaceCreateDeviceRGB();
    uint32_t bitmapInfo = isMono ? 0u : (2u | (2u << 12));
    YZCGContextRef ctx = fn_CGBitmapContextCreate(base, w, h, 8, bpr, cs, bitmapInfo);
    if (cs) fn_CGColorSpaceRelease(cs);
    if (!ctx) {
        fn_CVPixelBufferUnlockBaseAddress(pb, 0);
        fn_CVPixelBufferRelease(pb);
        fn_CGImageRelease(cg);
        return NULL;
    }

    YZCGRect rect = { { 0.0, 0.0 }, { (double)w, (double)h } };
    fn_CGContextDrawImage(ctx, rect, cg);
    fn_CGContextRelease(ctx);
    fn_CVPixelBufferUnlockBaseAddress(pb, 0);
    fn_CGImageRelease(cg);
    return pb;
}

static BOOL yz_saveImage(id self, SEL _cmd, YZCGImageRef image, NSURL *url, NSError **error) {
    NSError *origErr = nil;
    if (g_orig_saveImage && g_orig_saveImage(self, _cmd, image, url, &origErr)) {
        if (error) *error = origErr;
        return YES;
    }
    if (write_cgimage_compat(image, url, NO)) {
        if (error) *error = nil;
        return YES;
    }
    if (error) *error = origErr;
    return NO;
}

static BOOL yz_writeImageBuffer(id self, SEL _cmd, id imageBuffer, NSURL *url, NSError **error) {
    NSError *origErr = nil;
    if (g_orig_writeImageBuffer && g_orig_writeImageBuffer(self, _cmd, imageBuffer, url, &origErr)) {
        if (error) *error = origErr;
        return YES;
    }
    if (imageBuffer && url && [imageBuffer respondsToSelector:sel_registerName("CVPixelBuffer")]) {
        YZCVPixelBufferRef pb = ((YZCVPixelBufferRef (*)(id, SEL))objc_msgSend)(
            imageBuffer, sel_registerName("CVPixelBuffer"));
        if (pb) {
            uint32_t fmt = fn_CVPixelBufferGetPixelFormatType ? fn_CVPixelBufferGetPixelFormatType(pb) : 0;
            BOOL forcePNG = (fmt == 0x4C303038u);
            YZCGImageRef cg = cgimage_from_pixelbuffer(pb);
            if (cg) {
                BOOL ok = write_cgimage_compat(cg, url, forcePNG);
                fn_CGImageRelease(cg);
                if (ok) {
                    if (error) *error = nil;
                    return YES;
                }
            }
        }
    }
    if (error) *error = origErr;
    return NO;
}

static id yz_readImageBuffer(id self, SEL _cmd, NSURL *url, NSError **error) {
    NSError *origErr = nil;
    id res = g_orig_readImageBuffer ? g_orig_readImageBuffer(self, _cmd, url, &origErr) : nil;
    if (res) {
        if (error) *error = origErr;
        return res;
    }
    if (url) {
        NSString *name = url.lastPathComponent.lowercaseString ?: @"";
        BOOL preferMono = [name containsString:@"matte"];
        YZCVPixelBufferRef pb = pixelbuffer_from_url(url, preferMono);
        if (pb) {
            Class bufCls = objc_getClass("NUCVPixelBuffer");
            if (bufCls) {
                void *rawAlloc = ((void *(*)(id, SEL))objc_msgSend)((id)bufCls, sel_registerName("alloc"));
                void *rawInit = ((void *(*)(void *, SEL, YZCVPixelBufferRef))objc_msgSend)(
                    rawAlloc, sel_registerName("initWithCVPixelBuffer:"), pb);
                id obj = (__bridge_transfer id)rawInit;
                fn_CVPixelBufferRelease(pb);
                if (obj) {
                    if (error) *error = nil;
                    return obj;
                }
            } else {
                fn_CVPixelBufferRelease(pb);
            }
        }
    }
    if (error) *error = origErr;
    return nil;
}

static BOOL yz_saveLayerStack(id self, SEL _cmd, id stack, NSURL *url, NSUInteger options, NSError **error) {
    NSError *origErr = nil;
    if (g_orig_saveLayerStack && g_orig_saveLayerStack(self, _cmd, stack, url, options, &origErr)) {
        if (error) *error = origErr;
        return YES;
    }
    if (!stack || !url || !load_symbols()) {
        if (error) *error = origErr;
        return NO;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *fsErr = nil;
    if (![fm createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:&fsErr]) {
        if (error) *error = fsErr ?: origErr;
        return NO;
    }

    NSArray *layers = ((id (*)(id, SEL))objc_msgSend)(stack, sel_registerName("layers"));
    YZCGSize stackSize = ((YZCGSize (*)(id, SEL))objc_msgSend)(stack, sel_registerName("size"));
    id layout = ((id (*)(id, SEL))objc_msgSend)(stack, sel_registerName("layout"));
    BOOL depthEnabled = ((BOOL (*)(id, SEL))objc_msgSend)(stack, sel_registerName("depthEnabled"));
    BOOL parallaxDisabled = ((BOOL (*)(id, SEL))objc_msgSend)(stack, sel_registerName("parallaxDisabled"));
    double clockLum = ((double (*)(id, SEL))objc_msgSend)(stack, sel_registerName("clockAreaLuminance"));

    NSDictionary *layoutDict = nil;
    Class layoutCls = objc_getClass("PFParallaxLayout");
    if (layout && layoutCls && [layoutCls respondsToSelector:sel_registerName("dictionaryWithLayout:")]) {
        layoutDict = ((id (*)(id, SEL, id))objc_msgSend)(
            (id)layoutCls, sel_registerName("dictionaryWithLayout:"), layout);
    }

    NSMutableArray *layerMetas = [NSMutableArray array];
    NSUInteger idx = 0;
    for (id layer in layers) {
        NSString *ident = ((id (*)(id, SEL))objc_msgSend)(layer, sel_registerName("identifier")) ?: [NSString stringWithFormat:@"layer_%lu", (unsigned long)idx];
        YZCGRect frame = ((YZCGRect (*)(id, SEL))objc_msgSend)(layer, sel_registerName("frame"));
        double zPos = ((double (*)(id, SEL))objc_msgSend)(layer, sel_registerName("zPosition"));
        YZCVPixelBufferRef pb = ((YZCVPixelBufferRef (*)(id, SEL))objc_msgSend)(layer, sel_registerName("image"));
        if (!pb) {
            idx++;
            continue;
        }
        YZCGImageRef cg = cgimage_from_pixelbuffer(pb);
        if (!cg) {
            idx++;
            continue;
        }
        BOOL isFg = ((BOOL (*)(id, SEL))objc_msgSend)(layer, sel_registerName("isForeground"));
        BOOL usePNG = isFg || image_has_alpha(cg);
        NSString *fname = [NSString stringWithFormat:@"layer_%@_%lu.%@", ident, (unsigned long)idx, usePNG ? @"png" : @"jpg"];
        NSURL *fileURL = [url URLByAppendingPathComponent:fname];
        BOOL wrote = write_cgimage_compat(cg, fileURL, usePNG);
        fn_CGImageRelease(cg);
        if (!wrote) {
            if (error) *error = origErr;
            return NO;
        }
        [layerMetas addObject:@{
            @"identifier" : ident,
            @"filename" : fname,
            @"zPosition" : @(zPos),
            @"frame" : @[ @(frame.origin.x), @(frame.origin.y), @(frame.size.width), @(frame.size.height) ],
        }];
        idx++;
    }

    NSMutableDictionary *manifest = [NSMutableDictionary dictionary];
    manifest[@"yigitzra1nFormat"] = @(1);
    manifest[@"size"] = @[ @(stackSize.width), @(stackSize.height) ];
    manifest[@"depthEnabled"] = @(depthEnabled);
    manifest[@"parallaxDisabled"] = @(parallaxDisabled);
    manifest[@"clockAreaLuminance"] = @(clockLum);
    manifest[@"layers"] = layerMetas;
    if (layoutDict) manifest[@"layout"] = layoutDict;

    NSError *jsonErr = nil;
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:manifest options:0 error:&jsonErr];
    if (!jsonData) {
        if (error) *error = jsonErr ?: origErr;
        return NO;
    }
    NSURL *contentsURL = [url URLByAppendingPathComponent:@"Contents.json"];
    if (![jsonData writeToURL:contentsURL options:NSDataWritingAtomic error:&jsonErr]) {
        if (error) *error = jsonErr ?: origErr;
        return NO;
    }

    if (error) *error = nil;
    return YES;
}

static id yz_loadLayerStack(id self, SEL _cmd, NSURL *url, NSUInteger options, NSError **error) {
    if (url && load_symbols()) {
        NSURL *contentsURL = [url URLByAppendingPathComponent:@"Contents.json"];
        NSData *raw = [NSData dataWithContentsOfURL:contentsURL];
        if (raw) {
            id parsed = [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil];
            if ([parsed isKindOfClass:[NSDictionary class]] && parsed[@"yigitzra1nFormat"]) {
                NSDictionary *manifest = (NSDictionary *)parsed;
                Class layerCls = objc_getClass("PFParallaxLayer");
                Class stackCls = objc_getClass("PFParallaxLayerStack");
                Class layoutCls = objc_getClass("PFParallaxLayout");
                if (layerCls && stackCls) {
                    NSMutableArray *layers = [NSMutableArray array];
                    NSArray *metas = manifest[@"layers"];
                    for (NSDictionary *m in metas) {
                        NSString *ident = m[@"identifier"];
                        NSString *fname = m[@"filename"];
                        NSArray *fr = m[@"frame"];
                        NSNumber *zp = m[@"zPosition"];
                        if (!ident || !fname || fr.count != 4) continue;
                        NSURL *furl = [url URLByAppendingPathComponent:fname];
                        YZCVPixelBufferRef pb = pixelbuffer_from_url(furl, NO);
                        if (!pb) continue;
                        YZCGRect rect = {
                            { [fr[0] doubleValue], [fr[1] doubleValue] },
                            { [fr[2] doubleValue], [fr[3] doubleValue] }
                        };
                        id layer = ((id (*)(id, SEL, YZCVPixelBufferRef, YZCGRect, double, id))objc_msgSend)(
                            (id)layerCls,
                            sel_registerName("imageLayer:frame:zPosition:identifier:"),
                            pb,
                            rect,
                            zp ? [zp doubleValue] : 0.0,
                            ident);
                        fn_CVPixelBufferRelease(pb);
                        if (layer) [layers addObject:layer];
                    }
                    NSArray *szArr = manifest[@"size"];
                    YZCGSize sz = {
                        szArr.count == 2 ? [szArr[0] doubleValue] : 0.0,
                        szArr.count == 2 ? [szArr[1] doubleValue] : 0.0
                    };
                    id layout = nil;
                    NSDictionary *ld = manifest[@"layout"];
                    if (ld && layoutCls && [layoutCls respondsToSelector:sel_registerName("layoutWithDictionary:")]) {
                        layout = ((id (*)(id, SEL, id))objc_msgSend)(
                            (id)layoutCls, sel_registerName("layoutWithDictionary:"), ld);
                    }
                    BOOL depthEnabled = [manifest[@"depthEnabled"] boolValue];
                    BOOL parallaxDisabled = [manifest[@"parallaxDisabled"] boolValue];
                    double clockLum = [manifest[@"clockAreaLuminance"] doubleValue];
                    void *rawAlloc = ((void *(*)(id, SEL))objc_msgSend)((id)stackCls, sel_registerName("alloc"));
                    void *rawInit = ((void *(*)(void *, SEL, id, YZCGSize, id, BOOL, BOOL, double))objc_msgSend)(
                        rawAlloc,
                        sel_registerName("initWithLayers:size:layout:depthEnabled:parallaxDisabled:clockAreaLuminance:"),
                        layers,
                        sz,
                        layout,
                        depthEnabled,
                        parallaxDisabled,
                        clockLum);
                    id stack = (__bridge_transfer id)rawInit;
                    if (stack) {
                        if (error) *error = nil;
                        return stack;
                    }
                }
            }
        }
    }
    return g_orig_loadLayerStack ? g_orig_loadLayerStack(self, _cmd, url, options, error) : nil;
}

static void swizzle_class_method(const char *clsName, const char *selName, IMP newImp, void *origOut) {
    Class cls = objc_getClass(clsName);
    if (!cls) return;
    Method m = class_getClassMethod(cls, sel_registerName(selName));
    if (!m) return;
    IMP cur = method_getImplementation(m);
    if (cur == newImp) return;
    *(IMP *)origOut = cur;
    method_setImplementation(m, newImp);
}

__attribute__((constructor))
static void n71m_photosposterfix_init(void) {
    @autoreleasepool {
        if (!load_symbols()) return;
        dlopen("/System/Library/PrivateFrameworks/PhotosFormats.framework/PhotosFormats", RTLD_LAZY);
        dlopen("/System/Library/PrivateFrameworks/PhotoImaging.framework/PhotoImaging", RTLD_LAZY);
        swizzle_class_method("PFParallaxAssetResource", "saveImage:toURL:error:", (IMP)yz_saveImage, &g_orig_saveImage);
        swizzle_class_method("PFParallaxLayerStackArchiver", "saveLayerStack:toURL:options:error:", (IMP)yz_saveLayerStack, &g_orig_saveLayerStack);
        swizzle_class_method("PFParallaxLayerStackArchiver", "loadLayerStackFromURL:options:error:", (IMP)yz_loadLayerStack, &g_orig_loadLayerStack);
        swizzle_class_method("PIParallaxSegmentationItem", "writeImageBuffer:toURL:error:", (IMP)yz_writeImageBuffer, &g_orig_writeImageBuffer);
        swizzle_class_method("PIParallaxSegmentationItem", "readImageBufferFromURL:error:", (IMP)yz_readImageBuffer, &g_orig_readImageBuffer);
    }
}
