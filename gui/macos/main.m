#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#include <signal.h>
#include <unistd.h>

static NSString *resolvePythonPath(void) {
    NSArray<NSString *> *cands = @[
        @"/opt/homebrew/bin/python3",
        @"/usr/local/bin/python3",
        @"/usr/bin/python3"
    ];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in cands) {
        if ([fm isExecutableFileAtPath:p]) return p;
    }
    return @"/usr/bin/python3";
}

static void syncItemPreservingData(NSString *srcDir, NSString *dstDir, NSString *rel) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *src = [srcDir stringByAppendingPathComponent:rel];
    NSString *dst = [dstDir stringByAppendingPathComponent:rel];
    if (![fm fileExistsAtPath:src]) return;
    if ([[src stringByResolvingSymlinksInPath] isEqualToString:[dst stringByResolvingSymlinksInPath]]) return;

    NSTask *cp = [[NSTask alloc] init];
    cp.executableURL = [NSURL fileURLWithPath:@"/usr/bin/ditto"];
    cp.arguments = @[src, dst];
    @try {
        [cp launchAndReturnError:nil];
        [cp waitUntilExit];
    } @catch (NSException *ex) {
        (void)ex;
    }
}

static NSString *prepareWorkspaceAndInstall(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = NSHomeDirectory();
    NSString *appSup = [home stringByAppendingPathComponent:@"Library/Application Support/yigitzra1n"];
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
    NSString *resolvedBundle = [bundlePath stringByResolvingSymlinksInPath];
    NSString *bundleParent = [resolvedBundle stringByDeletingLastPathComponent];
    NSString *payloadDir = [resolvedBundle stringByAppendingPathComponent:@"Contents/Resources/payload"];
    NSString *installedScript = [appSup stringByAppendingPathComponent:@"yigitzra1n.sh"];
    NSString *installedApp = [appSup stringByAppendingPathComponent:@"yigitzra1n.app"];

    NSString *envRoot = [[[NSProcessInfo processInfo] environment] objectForKey:@"YIGITZRA1N_GUI_ROOT"];
    if (envRoot.length > 0 && [fm fileExistsAtPath:[envRoot stringByAppendingPathComponent:@"yigitzra1n.sh"]]) {
        return envRoot;
    }

    NSString *resolvedSup = [appSup stringByResolvingSymlinksInPath];
    NSString *resolvedParent = [bundleParent stringByResolvingSymlinksInPath];
    BOOL runningFromInstalled = [resolvedParent isEqualToString:resolvedSup];

    if (!runningFromInstalled && [fm fileExistsAtPath:[payloadDir stringByAppendingPathComponent:@"yigitzra1n.sh"]]) {
        [fm createDirectoryAtPath:appSup withIntermediateDirectories:YES attributes:nil error:nil];
        NSArray<NSString *> *items = @[
            @"yigitzra1n.sh", @"VERSION", @"LICENSE", @"README.md",
            @"config", @"entitlements", @"scripts", @"src", @"tools", @"gui"
        ];
        for (NSString *it in items) {
            syncItemPreservingData(payloadDir, appSup, it);
        }
        [fm createDirectoryAtPath:[appSup stringByAppendingPathComponent:@"ipsw"]
      withIntermediateDirectories:YES attributes:nil error:nil];

        if (![[resolvedBundle stringByResolvingSymlinksInPath] isEqualToString:[installedApp stringByResolvingSymlinksInPath]]) {
            NSTask *cpApp = [[NSTask alloc] init];
            cpApp.executableURL = [NSURL fileURLWithPath:@"/usr/bin/ditto"];
            cpApp.arguments = @[@"--norsrc", resolvedBundle, installedApp];
            @try {
                [cpApp launchAndReturnError:nil];
                [cpApp waitUntilExit];
            } @catch (NSException *ex) {
                (void)ex;
            }
        }
    }

    NSString *activeRoot = [fm fileExistsAtPath:installedScript] ? appSup : payloadDir;

    if ([fm fileExistsAtPath:installedApp]) {
        NSArray<NSString *> *appTargets = @[
            @"/Applications/yigitzra1n.app",
            [home stringByAppendingPathComponent:@"Applications/yigitzra1n.app"]
        ];
        for (NSString *linkPath in appTargets) {
            NSString *parentDir = [linkPath stringByDeletingLastPathComponent];
            if (![fm fileExistsAtPath:parentDir]) {
                [fm createDirectoryAtPath:parentDir withIntermediateDirectories:YES attributes:nil error:nil];
            }
            if (![fm isWritableFileAtPath:parentDir]) continue;
            NSDictionary *attrs = [fm attributesOfItemAtPath:linkPath error:nil];
            if (attrs != nil) {
                if ([attrs.fileType isEqualToString:NSFileTypeSymbolicLink]) {
                    NSString *curDest = [fm destinationOfSymbolicLinkAtPath:linkPath error:nil];
                    if ([curDest isEqualToString:installedApp]) break;
                    [fm removeItemAtPath:linkPath error:nil];
                } else {
                    break;
                }
            }
            if ([fm createSymbolicLinkAtPath:linkPath withDestinationPath:installedApp error:nil]) {
                break;
            }
        }
    }

    NSString *activeScript = [activeRoot stringByAppendingPathComponent:@"yigitzra1n.sh"];
    if ([fm fileExistsAtPath:activeScript]) {
        NSTask *initCli = [[NSTask alloc] init];
        initCli.executableURL = [NSURL fileURLWithPath:@"/bin/bash"];
        initCli.arguments = @[activeScript, @"--no-update", @"version"];
        NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
        env[@"YIGITZRA1N_QUIET_INSTALL"] = @"1";
        env[@"YIGITZRA1N_NO_UPDATE"] = @"1";
        initCli.environment = env;
        initCli.standardOutput = [NSFileHandle fileHandleWithNullDevice];
        initCli.standardError = [NSFileHandle fileHandleWithNullDevice];
        @try { [initCli launchAndReturnError:nil]; } @catch (NSException *ex) { (void)ex; }
    }

    return activeRoot;
}

@interface YigitzAppDelegate : NSObject <NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate>
@property (strong) NSWindow *window;
@property (strong) WKWebView *webView;
@property (strong) NSTask *bridgeTask;
@end

@implementation YigitzAppDelegate

- (void)showFatalError:(NSString *)title body:(NSString *)body {
    NSAlert *a = [[NSAlert alloc] init];
    a.alertStyle = NSAlertStyleCritical;
    a.messageText = title;
    a.informativeText = body;
    [a runModal];
    [NSApp terminate:nil];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    NSString *rootDir = prepareWorkspaceAndInstall();
    NSString *bridgePy = [rootDir stringByAppendingPathComponent:@"scripts/gui_bridge.py"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:bridgePy]) {
        [self showFatalError:@"yigitzra1n files not found"
                        body:[NSString stringWithFormat:@"Missing %@", bridgePy]];
        return;
    }

    NSPipe *outPipe = [NSPipe pipe];
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:resolvePythonPath()];
    task.arguments = @[bridgePy, @"--root", rootDir];
    task.currentDirectoryURL = [NSURL fileURLWithPath:rootDir];
    NSMutableDictionary *env = [[[NSProcessInfo processInfo] environment] mutableCopy];
    env[@"PATH"] = [NSString stringWithFormat:@"/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:%@",
                    env[@"PATH"] ?: @""];
    task.environment = env;
    task.standardOutput = outPipe;
    task.standardError = [NSFileHandle fileHandleWithNullDevice];

    NSError *err = nil;
    if (![task launchAndReturnError:&err]) {
        [self showFatalError:@"Failed to start yigitzra1n bridge"
                        body:err.localizedDescription ?: @"Unknown error"];
        return;
    }
    self.bridgeTask = task;

    NSFileHandle *fh = outPipe.fileHandleForReading;
    NSMutableData *buf = [NSMutableData data];
    NSString *readyLine = nil;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:8.0];
    while ([deadline timeIntervalSinceNow] > 0) {
        NSData *chunk = [fh availableData];
        if (chunk.length == 0) break;
        [buf appendData:chunk];
        NSString *s = [[NSString alloc] initWithData:buf encoding:NSUTF8StringEncoding];
        NSRange nl = [s rangeOfString:@"\n"];
        if (nl.location != NSNotFound) {
            readyLine = [[s substringToIndex:nl.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            break;
        }
    }

    if (![readyLine hasPrefix:@"READY "]) {
        [self showFatalError:@"yigitzra1n bridge failed to initialize"
                        body:readyLine ?: @"Timed out waiting for local bridge."];
        return;
    }
    NSArray<NSString *> *parts = [readyLine componentsSeparatedByString:@" "];
    if (parts.count < 3) {
        [self showFatalError:@"Invalid bridge handshake" body:readyLine];
        return;
    }
    NSString *port = parts[1];
    NSString *token = parts[2];
    NSString *urlStr = [NSString stringWithFormat:@"http://127.0.0.1:%@/?token=%@", port, token];

    NSRect frame = NSMakeRect(0, 0, 1080, 720);
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                              NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    NSWindow *win = [[NSWindow alloc] initWithContentRect:frame
                                                styleMask:style
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    win.title = @"yigitzra1n";
    win.minSize = NSMakeSize(760, 540);
    win.backgroundColor = [NSColor colorWithRed:0.12 green:0.12 blue:0.13 alpha:1.0];
    win.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [win center];

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    WKWebView *wv = [[WKWebView alloc] initWithFrame:win.contentView.bounds configuration:cfg];
    wv.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    wv.navigationDelegate = self;
    wv.UIDelegate = self;
    [wv setValue:@NO forKey:@"drawsBackground"];
    [win.contentView addSubview:wv];

    [wv loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:urlStr]]];
    self.window = win;
    self.webView = wv;
    [win makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    (void)sender;
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    if (self.bridgeTask && self.bridgeTask.isRunning) {
        [self.bridgeTask terminate];
        usleep(120000);
        if (self.bridgeTask.isRunning) {
            kill(self.bridgeTask.processIdentifier, SIGKILL);
        }
    }
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    (void)webView;
    NSURL *u = navigationAction.request.URL;
    if (u && ![u.host isEqualToString:@"127.0.0.1"] && ([u.scheme isEqualToString:@"http"] || [u.scheme isEqualToString:@"https"])) {
        [[NSWorkspace sharedWorkspace] openURL:u];
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
   forNavigationAction:(WKNavigationAction *)navigationAction windowFeatures:(WKWindowFeatures *)windowFeatures {
    (void)webView; (void)configuration; (void)windowFeatures;
    if (navigationAction.request.URL) {
        [[NSWorkspace sharedWorkspace] openURL:navigationAction.request.URL];
    }
    return nil;
}

- (void)webView:(WKWebView *)webView runJavaScriptAlertPanelWithMessage:(NSString *)message
initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))completionHandler {
    (void)webView; (void)frame;
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = @"yigitzra1n";
    a.informativeText = message ?: @"";
    [a runModal];
    completionHandler();
}

- (void)webView:(WKWebView *)webView runJavaScriptConfirmPanelWithMessage:(NSString *)message
initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(BOOL))completionHandler {
    (void)webView; (void)frame;
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = @"yigitzra1n";
    a.informativeText = message ?: @"";
    [a addButtonWithTitle:@"Continue"];
    [a addButtonWithTitle:@"Cancel"];
    completionHandler([a runModal] == NSAlertFirstButtonReturn);
}

@end

static void setupMainMenu(void) {
    NSMenu *bar = [[NSMenu alloc] init];
    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    [bar addItem:appItem];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:@"Quit yigitzra1n" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;

    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    [bar addItem:editItem];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = editMenu;

    [NSApp setMainMenu:bar];
}

int main(int argc, const char *argv[]) {
    (void)argc; (void)argv;
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        setupMainMenu();
        YigitzAppDelegate *del = [[YigitzAppDelegate alloc] init];
        [NSApp setDelegate:del];
        [NSApp run];
    }
    return 0;
}
