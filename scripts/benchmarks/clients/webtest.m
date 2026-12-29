// Does WebKit paint on this machine? One window, six bare web views side by
// side, each a page of one colour, with the settings DreaMail's message view
// has added one by one. compare.py `paint` looks for the colours on the
// screen. Not an app of the comparison.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

@interface NSObject (WebKitFeature)
- (NSString *)key;
@end
@interface WKPreferences (WebKitFeature)
+ (NSArray *)_features;
- (void)_setEnabled:(BOOL)enabled forFeature:(id)feature;
@end

@interface Watcher : NSObject <WKNavigationDelegate>
@property NSString *name;
@end
@implementation Watcher
- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation {
    fprintf(stderr, "%s: loaded\n", self.name.UTF8String);
    [view takeSnapshotWithConfiguration:nil completionHandler:^(NSImage *image, NSError *error) {
        NSBitmapImageRep *bitmap = image ? [NSBitmapImageRep imageRepWithData:image.TIFFRepresentation] : nil;
        NSColor *color = [bitmap colorAtX:bitmap.pixelsWide / 2 y:bitmap.pixelsHigh * 3 / 4];
        fprintf(stderr, "%s: snapshot %s %s\n", self.name.UTF8String, color.description.UTF8String ?: "none", error.description.UTF8String ?: "");
    }];
}
- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    fprintf(stderr, "%s: failed %s\n", self.name.UTF8String, error.description.UTF8String);
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view { fprintf(stderr, "%s: the web process ended\n", self.name.UTF8String); }
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 300, 1200, 400)
                                                       styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing:NSBackingStoreBuffered defer:NO];
        window.title = @"webtest";
        window.contentView.wantsLayer = YES;
        NSArray *names = @[ @"bare", @"no background", @"clipped", @"clipped, no background", @"private store", @"no GPU process" ];
        NSArray *colors = @[ @"c00000", @"00a000", @"0000c0", @"c000c0", @"00a0a0", @"c08000" ];
        NSMutableArray *kept = [NSMutableArray new];
        for (NSUInteger i = 0; i < names.count; i++) {
            WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
            if (i == 4) configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
            if ([WKPreferences respondsToSelector:@selector(_features)]) {
                for (id feature in [WKPreferences _features]) {
                    NSString *key = [feature respondsToSelector:@selector(key)] ? [feature key] : @"";
                    if (![key containsString:@"GPUProcess"]) continue;
                    if (i == 0) fprintf(stderr, "feature %s\n", key.UTF8String);
                    if (i == 5) [configuration.preferences _setEnabled:NO forFeature:feature];
                }
            }
            WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(i * 200, 0, 200, 400) configuration:configuration];
            if (i == 1 || i == 3) [view setValue:@NO forKey:@"drawsBackground"];
            if ((i == 2 || i == 3) && [view respondsToSelector:NSSelectorFromString(@"_setClipsToVisibleRect:")])
                [view setValue:@YES forKey:@"clipsToVisibleRect"];
            Watcher *watcher = [Watcher new];
            watcher.name = names[i];
            view.navigationDelegate = watcher;
            [kept addObject:watcher];
            [window.contentView addSubview:view];
            [view loadHTMLString:[NSString stringWithFormat:@"<html><body style='margin:0'><h2>%@</h2><div style='background:#%@;height:300px;color:#fff'>text</div></body></html>",
                                  names[i], colors[i]] baseURL:nil];
        }
        [window makeKeyAndOrderFront:nil];
        [app activateIgnoringOtherApps:YES];
        // WebKit paints only for a window that macOS calls visible.
        [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *timer) {
            fprintf(stderr, "active %d, key %d, visible by occlusion state %d, display asleep %d\n", app.active, window.keyWindow,
                    (window.occlusionState & NSWindowOcclusionStateVisible) != 0, CGDisplayIsAsleep(CGMainDisplayID()));
        }];
        [app run];
    }
}
