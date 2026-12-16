#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

// CoreGraphics does not expose these classes in the public SDK. Resolve at
// runtime so a missing or changed implementation never prevents app launch.
@protocol MiaoDisplay
- (id)initWithDescriptor:(id)descriptor;
- (id)initWithWidth:(unsigned)width height:(unsigned)height refreshRate:(double)hz;
- (BOOL)applySettings:(id)settings;
- (unsigned)displayID;
@end

static id<MiaoDisplay> sessionDisplay;

static id<MiaoDisplay> makeDisplay(BOOL retina) {
    id desc = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
    id settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
    Class mode = NSClassFromString(@"CGVirtualDisplayMode");
    Class display = NSClassFromString(@"CGVirtualDisplay");
    if (!desc || !settings || !mode || !display) return nil;
    [desc setValue:@"MiaoDesk" forKey:@"name"];
    [desc setValue:dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0) forKey:@"queue"];
    [desc setValue:@(0x4d44) forKey:@"vendorID"];
    [desc setValue:@(0x1501) forKey:@"productID"];
    [desc setValue:@(getpid()) forKey:@"serialNum"];
    if ([desc respondsToSelector:@selector(setSerialNumber:)])
        [desc setValue:@(getpid()) forKey:@"serialNumber"];
    [desc setValue:@7680 forKey:@"maxPixelsWide"];
    [desc setValue:@7680 forKey:@"maxPixelsHigh"];
    [desc setValue:[NSValue valueWithSize:CGSizeMake(600, 337)] forKey:@"sizeInMillimeters"];
    [desc setValue:[NSValue valueWithPoint:CGPointMake(0.3127, 0.329)] forKey:@"whitePoint"];
    [desc setValue:[NSValue valueWithPoint:CGPointMake(0.64, 0.33)] forKey:@"redPrimary"];
    [desc setValue:[NSValue valueWithPoint:CGPointMake(0.30, 0.60)] forKey:@"greenPrimary"];
    [desc setValue:[NSValue valueWithPoint:CGPointMake(0.15, 0.06)] forKey:@"bluePrimary"];
    NSMutableArray *modes = [NSMutableArray array];
    for (NSNumber *number in @[@1920, @2560, @3840, @1280, @960]) {
        unsigned w = number.unsignedIntValue, h = w * 9 / 16;
        [modes addObject:[(id<MiaoDisplay>)[mode alloc] initWithWidth:w height:h refreshRate:60]];
        [modes addObject:[(id<MiaoDisplay>)[mode alloc] initWithWidth:h height:w refreshRate:60]];
    }
    [settings setValue:@(retina) forKey:@"hiDPI"];
    [settings setValue:modes forKey:@"modes"];
    id<MiaoDisplay> screen = [(id<MiaoDisplay>)[display alloc] initWithDescriptor:desc];
    return [screen applySettings:settings] ? screen : nil;
}

extern "C" unsigned miao_start_display() {
    @autoreleasepool {
        CGDirectDisplayID ids[32];
        uint32_t count = 0;
        if (CGGetOnlineDisplayList(32, ids, &count) != kCGErrorSuccess) return 0;
        for (uint32_t i=0; i<count; ++i) {
            // WindowServer can supply a 'virt' placeholder on a headless Mac.
            if (CGDisplayIsBuiltin(ids[i]) || CGDisplayModelNumber(ids[i]) != 0x76697274)
                return 0;
        }
        @try {
            sessionDisplay = makeDisplay(YES) ?: makeDisplay(NO);
            return sessionDisplay ? sessionDisplay.displayID : UINT32_MAX;
        } @catch (NSException *exception) {
            sessionDisplay = nil;
            return UINT32_MAX;
        }
    }
}

// Closing the parent's pipe, including on a crash, releases the WindowServer
// client even on macOS versions that keep the first display alive after ARC.
int main() {
    unsigned display = miao_start_display();
    if (!display || display == UINT32_MAX) return 1;
    printf("%u\n", display);
    fflush(stdout);
    while (getchar() != EOF) {}
    sessionDisplay = nil;
    return 0;
}
