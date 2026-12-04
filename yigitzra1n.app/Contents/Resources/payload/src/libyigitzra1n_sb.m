#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSValue.h>
#include <dlfcn.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

typedef struct { double width; double height; } YGSize;
typedef struct { double x; double y; } YGPoint;
typedef struct { YGPoint origin; YGSize size; } YGRect;
typedef struct { double top; double left; double bottom; double right; } YGEdgeInsets;

static inline YGSize YGSizeMake(double w, double h) { YGSize s = {w, h}; return s; }
static inline YGRect YGRectMake(double x, double y, double w, double h) { YGRect r = {{x, y}, {w, h}}; return r; }

#define YG_SB_PREFS_PATH "/var/mobile/Library/Preferences/com.yigitzra1n.sb.plist"
#define YG_SB_LOG_PATH   "/tmp/yigitzra1n_sb_tweak.log"
#define MG_PLIST_PATH    "/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist"

static double (*g_orig_maxCornerRadius)(id, SEL) = NULL;
static double (*g_orig_minCornerRadius)(id, SEL) = NULL;
static YGSize (*g_orig_sensorSize)(id, SEL) = NULL;
static YGSize (*g_orig_inertSize)(id, SEL) = NULL;
static YGSize (*g_orig_minCompactSize)(id, SEL) = NULL;
static Class (*g_orig_sbVisualProviderClass)(id, SEL) = NULL;
static Class (*g_orig_vpSubclass)(id, SEL, id, id) = NULL;
static YGRect (*g_orig_sensorAreaRect)(id, SEL) = NULL;
static double (*g_orig_trailingScale)(id, SEL, double, BOOL) = NULL;
static YGEdgeInsets (*g_orig_portraitInsets)(id, SEL) = NULL;
static void (*g_orig_viewSetContCR)(id, SEL, double) = NULL;
static void (*g_orig_setCAFlipbook)(id, SEL, BOOL) = NULL;
static void (*g_orig_setFlipbookDisabled)(id, SEL, BOOL) = NULL;

static Class g_forced_vp_class = Nil;
static BOOL g_home_safe_area = NO;
static BOOL g_compact_di = NO;
static BOOL g_logged_sensor_rect = NO;

static void write_log(const char *msg) {
    FILE *fp = fopen(YG_SB_LOG_PATH, "a");
    if (!fp) return;
    fprintf(fp, "%s\n", msg);
    fclose(fp);
}

static BOOL read_mg_has_dynamic_island(void) {
    NSDictionary *mg = [NSDictionary dictionaryWithContentsOfFile:@MG_PLIST_PATH];
    if (![mg isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *ce = mg[@"CacheExtra"];
    if (![ce isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *art = ce[@"oPeik/9e8lQWMszEjbPzng"];
    if (![art isKindOfClass:[NSDictionary class]]) return NO;
    NSInteger sub = [art[@"ArtworkDeviceSubType"] integerValue];
    return (sub == 2556 || sub == 2796);
}

static double yg_maxCornerRadius(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return 43.67;
}

static double yg_minCornerRadius(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return 16.0;
}

static YGSize yg_compactSize(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return YGSizeMake(96.0, 32.0);
}

static BOOL is_aperture_view(id obj) {
    if (!obj) return NO;
    const char *cn = class_getName(object_getClass(obj));
    if (!cn) return NO;
    return (strstr(cn, "SystemAperture") != NULL || strstr(cn, "SBSA") != NULL);
}

static void yg_viewSetContCR(id self, SEL _cmd, double r) {
    if (r > 45.0 && r < 260.0 && pthread_main_np() != 0 && is_aperture_view(self)) {
        r = 43.67;
    }
    if (g_orig_viewSetContCR) g_orig_viewSetContCR(self, _cmd, r);
}

static YGSize yg_dsSensorAreaSize(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return g_compact_di ? YGSizeMake(96.0, 32.0) : YGSizeMake(125.0, 36.67);
}

static YGRect yg_dsSensorAreaRect(id self, SEL _cmd) {
    YGRect orig = g_orig_sensorAreaRect ? g_orig_sensorAreaRect(self, _cmd) : YGRectMake(0, 0, 0, 0);
    double w = g_compact_di ? 96.0 : 125.0;
    double h = g_compact_di ? 32.0 : 36.67;
    double x = (375.0 - w) / 2.0;
    double y = 11.33;
    if (!g_logged_sensor_rect) {
        g_logged_sensor_rect = YES;
        char buf[192];
        snprintf(buf, sizeof(buf), "ds sensorAreaRect orig=(%.1f,%.1f,%.1f,%.1f) -> (%.1f,%.2f,%.1f,%.2f)",
                 orig.origin.x, orig.origin.y, orig.size.width, orig.size.height, x, y, w, h);
        write_log(buf);
    }
    return YGRectMake(x, y, w, h);
}

static double yg_dsTargetWidth(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return 375.0;
}

static double yg_dsTrailingScale(id self, SEL _cmd, double width, BOOL privacy) {
    double orig = g_orig_trailingScale ? g_orig_trailingScale(self, _cmd, width, privacy) : 1.0;
    double scaled = orig * 1.15;
    return scaled > 1.15 ? 1.15 : scaled;
}

static double yg_dsItemSpacing(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return 3.5;
}

static Class yg_sbVisualProviderClass(id self, SEL _cmd) {
    if (g_forced_vp_class != Nil) {
        return g_forced_vp_class;
    }
    return g_orig_sbVisualProviderClass ? g_orig_sbVisualProviderClass(self, _cmd) : Nil;
}

static Class yg_vpSubclass(id self, SEL _cmd, id screen, id info) {
    if (g_forced_vp_class != Nil) {
        return g_forced_vp_class;
    }
    return g_orig_vpSubclass ? g_orig_vpSubclass(self, _cmd, screen, info) : Nil;
}

static YGEdgeInsets yg_portraitInsets(id self, SEL _cmd) {
    YGEdgeInsets zero = {0.0, 0.0, 0.0, 0.0};
    YGEdgeInsets ins = g_orig_portraitInsets ? g_orig_portraitInsets(self, _cmd) : zero;
    if (g_home_safe_area && self) {
        NSUInteger cols = ((NSUInteger (*)(id, SEL))objc_msgSend)(self, sel_registerName("numberOfPortraitColumns"));
        NSUInteger rows = ((NSUInteger (*)(id, SEL))objc_msgSend)(self, sel_registerName("numberOfPortraitRows"));
        if (cols == 4 && rows == 6 && ins.top > 0.0 && ins.top < 50.0) {
            ins.top = g_compact_di ? 50.0 : 56.0;
            if (ins.bottom > 125.0) ins.bottom = 122.0;
        }
    }
    return ins;
}

static BOOL yg_retNO(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return NO;
}

static BOOL yg_retYES(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return YES;
}

static void yg_setCAFlipbookEnabled(id self, SEL _cmd, BOOL enabled) {
    (void)enabled;
    if (g_orig_setCAFlipbook) g_orig_setCAFlipbook(self, _cmd, NO);
}

static void yg_setFlipbookDisabled(id self, SEL _cmd, BOOL disabled) {
    (void)disabled;
    if (g_orig_setFlipbookDisabled) g_orig_setFlipbookDisabled(self, _cmd, YES);
}

__attribute__((constructor))
static void yigitzra1n_sb_init(void) {
    @autoreleasepool {
        NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:@YG_SB_PREFS_PATH];
        if (![prefs isKindOfClass:[NSDictionary class]]) {
            return;
        }

        BOOL mgDi = read_mg_has_dynamic_island();
        BOOL diPref = (prefs[@"dynamic_island_enabled"] != nil) ? [prefs[@"dynamic_island_enabled"] boolValue] : mgDi;
        BOOL diActive = mgDi && diPref;

        BOOL fixCorners = diActive && [prefs[@"fix_di_corners"] boolValue];
        BOOL compactDi = diActive && [prefs[@"compact_di"] boolValue];
        BOOL homeSafeArea = diActive && [prefs[@"home_safe_area"] boolValue];
        NSString *sbStyle = (diActive && [prefs[@"status_bar_style"] isKindOfClass:[NSString class]]) ? prefs[@"status_bar_style"] : @"";
        BOOL aodLcdFix = [prefs[@"aod_lcd_fix"] boolValue];
        g_compact_di = compactDi;

        if (!fixCorners && !compactDi && !homeSafeArea && sbStyle.length == 0 && !aodLcdFix) {
            return;
        }

        if (fixCorners || compactDi) {
            dlopen("/System/Library/PrivateFrameworks/SpringBoardUIServices.framework/SpringBoardUIServices", RTLD_LAZY);
            Class lm = objc_getClass("SBUISystemApertureLayoutMetrics");
            if (lm) {
                if (fixCorners) {
                    Method m = class_getInstanceMethod(lm, sel_registerName("maximumContinuousCornerRadius"));
                    if (m) {
                        g_orig_maxCornerRadius = (double (*)(id, SEL))method_getImplementation(m);
                        method_setImplementation(m, (IMP)yg_maxCornerRadius);
                        write_log("hooked maximumContinuousCornerRadius -> 43.67");
                    }
                    dlopen("/System/Library/PrivateFrameworks/UIKitCore.framework/UIKitCore", RTLD_LAZY);
                    Class uiv = objc_getClass("UIView");
                    if (uiv) {
                        Method vcr = class_getInstanceMethod(uiv, sel_registerName("_setContinuousCornerRadius:"));
                        if (vcr) {
                            g_orig_viewSetContCR = (void (*)(id, SEL, double))method_getImplementation(vcr);
                            method_setImplementation(vcr, (IMP)yg_viewSetContCR);
                        }
                    }
                }
                if (compactDi) {
                    Method ms = class_getInstanceMethod(lm, sel_registerName("sensorRegionSize"));
                    if (ms) {
                        g_orig_sensorSize = (YGSize (*)(id, SEL))method_getImplementation(ms);
                        method_setImplementation(ms, (IMP)yg_compactSize);
                    }
                    Method mi = class_getInstanceMethod(lm, sel_registerName("_inertSize"));
                    if (mi) {
                        g_orig_inertSize = (YGSize (*)(id, SEL))method_getImplementation(mi);
                        method_setImplementation(mi, (IMP)yg_compactSize);
                    }
                    Method mc = class_getInstanceMethod(lm, sel_registerName("minimumCompactSize"));
                    if (mc) {
                        g_orig_minCompactSize = (YGSize (*)(id, SEL))method_getImplementation(mc);
                        method_setImplementation(mc, (IMP)yg_compactSize);
                    }
                    Method mr = class_getInstanceMethod(lm, sel_registerName("minimumContinuousCornerRadius"));
                    if (mr) {
                        g_orig_minCornerRadius = (double (*)(id, SEL))method_getImplementation(mr);
                        method_setImplementation(mr, (IMP)yg_minCornerRadius);
                    }
                    write_log("hooked compact_di -> 96x32 r=16");
                }
            }
        }

        if (homeSafeArea) {
            dlopen("/System/Library/PrivateFrameworks/SpringBoardHome.framework/SpringBoardHome", RTLD_LAZY);
            Class cfg = objc_getClass("SBIconListGridLayoutConfiguration");
            if (cfg) {
                Method m = class_getInstanceMethod(cfg, sel_registerName("portraitLayoutInsets"));
                if (m) {
                    g_home_safe_area = YES;
                    g_orig_portraitInsets = (YGEdgeInsets (*)(id, SEL))method_getImplementation(m);
                    method_setImplementation(m, (IMP)yg_portraitInsets);
                    write_log(compactDi ? "hooked portraitLayoutInsets -> top=50" : "hooked portraitLayoutInsets -> top=56");
                }
            }
        }

        if ([sbStyle isEqualToString:@"dynamic_split"]) {
            dlopen("/System/Library/PrivateFrameworks/UIKitCore.framework/UIKitCore", RTLD_LAZY);
            Class targetCls = objc_getClass("_UIStatusBarVisualProvider_DynamicSplit");
            if (targetCls) {
                g_forced_vp_class = targetCls;
                Class sbCls = objc_getClass("_UIStatusBar");
                if (sbCls) {
                    Method m = class_getInstanceMethod(sbCls, sel_registerName("_visualProviderClass"));
                    if (m) {
                        g_orig_sbVisualProviderClass = (Class (*)(id, SEL))method_getImplementation(m);
                        method_setImplementation(m, (IMP)yg_sbVisualProviderClass);
                    }
                }
                const char *bases[] = {
                    "_UIStatusBarVisualProvider_iOS",
                    "_UIStatusBarVisualProvider_Phone",
                    "_UIStatusBarVisualProvider_Split",
                    "_UIStatusBarVisualProvider_DynamicSplit",
                    NULL
                };
                for (int bi = 0; bases[bi] != NULL; bi++) {
                    Class bc = objc_getClass(bases[bi]);
                    if (!bc) continue;
                    Method m = class_getClassMethod(bc, sel_registerName("visualProviderSubclassForScreen:visualProviderInfo:"));
                    if (m && method_getImplementation(m) != (IMP)yg_vpSubclass) {
                        if (!g_orig_vpSubclass) g_orig_vpSubclass = (Class (*)(id, SEL, id, id))method_getImplementation(m);
                        method_setImplementation(m, (IMP)yg_vpSubclass);
                    }
                }
                Method srm = class_getInstanceMethod(targetCls, sel_registerName("sensorAreaRect"));
                if (srm) {
                    g_orig_sensorAreaRect = (YGRect (*)(id, SEL))method_getImplementation(srm);
                    method_setImplementation(srm, (IMP)yg_dsSensorAreaRect);
                }
                Method ssm = class_getInstanceMethod(targetCls, sel_registerName("sensorAreaSize"));
                if (ssm) method_setImplementation(ssm, (IMP)yg_dsSensorAreaSize);
                Method twm = class_getInstanceMethod(targetCls, sel_registerName("effectiveTargetDisplayWidth"));
                if (twm) method_setImplementation(twm, (IMP)yg_dsTargetWidth);
                Method tsm = class_getInstanceMethod(targetCls, sel_registerName("trailingScaleForWidth:includingPrivacyIndicator:"));
                if (tsm) {
                    g_orig_trailingScale = (double (*)(id, SEL, double, BOOL))method_getImplementation(tsm);
                    method_setImplementation(tsm, (IMP)yg_dsTrailingScale);
                }
                Method ism = class_getInstanceMethod(targetCls, sel_registerName("itemSpacing"));
                if (ism) method_setImplementation(ism, (IMP)yg_dsItemSpacing);
                write_log("hooked DynamicSplit clean");
            }
        }

        if (aodLcdFix) {
            dlopen("/System/Library/PrivateFrameworks/BacklightServicesHost.framework/BacklightServicesHost", RTLD_LAZY);
            Class osCls = objc_getClass("BLSHBacklightOSInterfaceProvider");
            if (osCls) {
                Method mSup = class_getInstanceMethod(osCls, sel_registerName("supportsFlipbookState"));
                if (mSup) method_setImplementation(mSup, (IMP)yg_retNO);
                Method mEn = class_getInstanceMethod(osCls, sel_registerName("isCAFlipbookEnabled"));
                if (mEn) method_setImplementation(mEn, (IMP)yg_retNO);
                Method mSet = class_getInstanceMethod(osCls, sel_registerName("setCAFlipbookEnabled:"));
                if (mSet) {
                    g_orig_setCAFlipbook = (void (*)(id, SEL, BOOL))method_getImplementation(mSet);
                    method_setImplementation(mSet, (IMP)yg_setCAFlipbookEnabled);
                }
            }
            Class tmCls = objc_getClass("BLSHBacklightTransitionStateMachine");
            if (tmCls) {
                Method mDis = class_getInstanceMethod(tmCls, sel_registerName("isFlipbookDisabled"));
                if (mDis) method_setImplementation(mDis, (IMP)yg_retYES);
                Method mSetDis = class_getInstanceMethod(tmCls, sel_registerName("setFlipbookDisabled:"));
                if (mSetDis) {
                    g_orig_setFlipbookDisabled = (void (*)(id, SEL, BOOL))method_getImplementation(mSetDis);
                    method_setImplementation(mSetDis, (IMP)yg_setFlipbookDisabled);
                }
            }
            write_log("hooked AOD LCD flipbook disable");
        }
    }
}
