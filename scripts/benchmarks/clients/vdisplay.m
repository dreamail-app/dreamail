// A second, larger display for a runner whose own is too small for a
// 1320 x 800 window: vdisplay W H makes it the main one and keeps it while
// it runs. CGVirtualDisplay is a private class: throwaway runners only.
#import <AppKit/AppKit.h>

@interface CGVirtualDisplayDescriptor : NSObject
@property(retain, nonatomic) dispatch_queue_t queue;
@property(retain, nonatomic) NSString *name;
@property(nonatomic) unsigned int maxPixelsWide, maxPixelsHigh, serialNum, productID, vendorID;
@property(nonatomic) CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic) unsigned int hiDPI;
@property(retain, nonatomic) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly, nonatomic) unsigned int displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc < 3 || !NSClassFromString(@"CGVirtualDisplay")) { fprintf(stderr, "no virtual display here\n"); return 1; }
        [NSApplication sharedApplication];
        unsigned int width = atoi(argv[1]), height = atoi(argv[2]);
        CGVirtualDisplayDescriptor *descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        descriptor.queue = dispatch_get_main_queue();
        descriptor.name = @"Benchmark";
        descriptor.maxPixelsWide = width;
        descriptor.maxPixelsHigh = height;
        descriptor.sizeInMillimeters = CGSizeMake(width * 0.2646, height * 0.2646);
        descriptor.serialNum = 1;
        descriptor.productID = 0x1234;
        descriptor.vendorID = 0x3456;
        CGVirtualDisplay *display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
        CGVirtualDisplaySettings *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        settings.hiDPI = 0;
        settings.modes = @[ [[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:width height:height refreshRate:60] ];
        if (![display applySettings:settings]) { fprintf(stderr, "the virtual display was refused\n"); return 1; }
        CGDirectDisplayID old = CGMainDisplayID();
        sleep(2);
        CGDisplayConfigRef config;
        CGBeginDisplayConfiguration(&config);
        CGConfigureDisplayOrigin(config, display.displayID, 0, 0);
        CGConfigureDisplayOrigin(config, old, (int32_t)width, 0);
        CGError error = CGCompleteDisplayConfiguration(config, kCGConfigureForSession);
        printf("display %u, was %u, result %d, main now %u\n", display.displayID, old, error, CGMainDisplayID());
        fflush(stdout);
        dispatch_main();
    }
}
