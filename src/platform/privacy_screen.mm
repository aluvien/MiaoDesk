#import <Cocoa/Cocoa.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <Accelerate/Accelerate.h>
#import <ImageIO/ImageIO.h>
#include <atomic>

API_AVAILABLE(macos(12.3))
@interface MiaoCover : NSObject <SCStreamOutput, SCStreamDelegate>
@property(nonatomic,strong) NSPanel *panel;
@property(nonatomic) NSInteger windowID;
@property(nonatomic,strong) SCStream *stream;
@property(nonatomic,strong) dispatch_semaphore_t ready;
@property(atomic) BOOL failed;
@property(nonatomic,strong) id frame;
@property(nonatomic) BOOL fresh;
@end

@implementation MiaoCover
- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    self.failed = YES;
    dispatch_semaphore_signal(self.ready);
}
- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sample
        ofType:(SCStreamOutputType)type {
    if (!CMSampleBufferIsValid(sample)) return;
    NSArray *attachments = (__bridge NSArray *)CMSampleBufferGetSampleAttachmentsArray(sample, false);
    NSNumber *status = attachments.firstObject[SCStreamFrameInfoStatus];
    if (!status || status.integerValue != SCFrameStatusComplete) return;
    CVPixelBufferRef pixels = CMSampleBufferGetImageBuffer(sample);
    if (!pixels || CVPixelBufferGetPixelFormatType(pixels) != kCVPixelFormatType_32BGRA) return;
    @synchronized(self) { self.frame = (__bridge id)pixels; self.fresh = YES; }
    dispatch_semaphore_signal(self.ready);
}
@end

static NSDictionary *active;
static std::atomic_bool enabled(false);

extern "C" bool MiaoCoverSupported() {
    if (@available(macOS 12.3, *)) return NSApp != nil && CGPreflightScreenCaptureAccess();
    return false;
}

static void closeCovers(NSDictionary *covers) API_AVAILABLE(macos(12.3)) {
    for (MiaoCover *c in covers.allValues) [c.stream stopCaptureWithCompletionHandler:nil];
    void (^hide)(void) = ^{
        for (MiaoCover *c in covers.allValues) [c.panel orderOut:nil];
    };
    if (NSThread.isMainThread) hide(); else dispatch_sync(dispatch_get_main_queue(), hide);
}

extern "C" void MiaoCoverStop() {
    if (@available(macOS 12.3, *)) {
        NSDictionary *covers;
        @synchronized(MiaoCover.class) {
            enabled = false;
            covers = active;
            active = nil;
        }
        if (covers) closeCovers(covers);
    }
}

static NSImage *coverImage(const uint8_t *data, size_t len) {
    if (!len || len > 5242880) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithData(
        (__bridge CFDataRef)[NSData dataWithBytes:data length:len], nullptr);
    if (!src) return nil;
    NSString *type = (__bridge NSString *)CGImageSourceGetType(src);
    NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, nil));
    NSInteger w = [props[(__bridge NSString *)kCGImagePropertyPixelWidth] integerValue];
    NSInteger h = [props[(__bridge NSString *)kCGImagePropertyPixelHeight] integerValue];
    CGImageRef image = nullptr;
    if (([type isEqual:@"public.jpeg"] || [type isEqual:@"public.png"]) &&
        w >= 1920 && h >= 1080 && w <= 16384 && h <= 16384 && w*h <= 64000000) {
        image = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)@{
            (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@4096
        });
    }
    CFRelease(src);
    if (!image) return nil;
    NSImage *result = [[NSImage alloc] initWithCGImage:image size:NSZeroSize];
    CGImageRelease(image);
    return result;
}

static void setCoverImage(NSPanel *panel, NSImage *image) {
    NSView *v = panel.contentView;
    for (NSView *view in [v.subviews copy]) [view removeFromSuperview];
    if (image) {
        NSImageView *iv = [[NSImageView alloc] initWithFrame:v.bounds];
        iv.image = image;
        iv.imageScaling = NSImageScaleProportionallyUpOrDown;
        [v addSubview:iv];
    } else {
        NSTextField *label = [NSTextField labelWithString:@"MiaoDesk · 妙连\n远程控制中"];
        label.alignment = NSTextAlignmentCenter;
        label.textColor = NSColor.whiteColor;
        label.font = [NSFont systemFontOfSize:22 weight:NSFontWeightMedium];
        [label sizeToFit];
        [label setFrameOrigin:NSMakePoint(NSMidX(v.bounds)-NSWidth(label.frame)/2,
                                           NSMidY(v.bounds)-NSHeight(label.frame)/2)];
        [v addSubview:label];
    }
}

static bool present(NSMutableDictionary *covers, NSImage *image) API_AVAILABLE(macos(12.3)) {
    dispatch_sync(dispatch_get_main_queue(), ^{
        for (NSScreen *screen in NSScreen.screens) {
            MiaoCover *c = [MiaoCover new];
            c.ready = dispatch_semaphore_create(0);
            NSPanel *panel = [[NSPanel alloc] initWithContentRect:screen.frame
                styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                backing:NSBackingStoreBuffered defer:NO];
            panel.releasedWhenClosed = NO;
            panel.hidesOnDeactivate = NO;
            panel.ignoresMouseEvents = YES;
            panel.hasShadow = NO;
            panel.opaque = YES;
            panel.backgroundColor = NSColor.blackColor;
            panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary;
            panel.level = kCGScreenSaverWindowLevel;
            setCoverImage(panel, image);
            c.panel = panel;
            covers[screen.deviceDescription[@"NSScreenNumber"]] = c;
            [panel orderFrontRegardless];
            [panel display];
            c.windowID = panel.windowNumber;
        }
    });
    if (!covers.count) return false;
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC);
    // WindowServer may publish new panel IDs one refresh after orderFront.
    __block SCShareableContent *content;
    NSMutableArray *excluded = [NSMutableArray array];
    for (int attempt = 0; attempt < 3; ++attempt) {
        dispatch_semaphore_t signal = dispatch_semaphore_create(0);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, attempt * 35 * NSEC_PER_MSEC),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:YES
                completionHandler:^(SCShareableContent *result, NSError *error) {
                    content = error ? nil : result;
                    dispatch_semaphore_signal(signal);
                }];
        });
        if (dispatch_semaphore_wait(signal, deadline) || !content) return false;
        [excluded removeAllObjects];
        for (SCWindow *win in content.windows) {
            for (MiaoCover *c in covers.allValues)
                if (win.windowID == c.windowID) [excluded addObject:win];
        }
        if (excluded.count == covers.count) break;
    }
    if (excluded.count != covers.count) return false;
    for (SCDisplay *display in content.displays) {
        MiaoCover *c = covers[@(display.displayID)];
        if (!c) continue;
        SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:excluded];
        SCStreamConfiguration *config = [SCStreamConfiguration new];
        config.width = display.width;
        config.height = display.height;
        config.pixelFormat = kCVPixelFormatType_32BGRA;
        config.showsCursor = NO;
        config.queueDepth = 4;
        config.minimumFrameInterval = CMTimeMake(1,60);
        c.stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:c];
        if (![c.stream addStreamOutput:c type:SCStreamOutputTypeScreen
            sampleHandlerQueue:dispatch_queue_create("me.aluvien.miaodesk.cover",NULL) error:nil]) return false;
        [c.stream startCaptureWithCompletionHandler:^(NSError *error) {
            if (error) { c.failed = YES; dispatch_semaphore_signal(c.ready); }
        }];
    }
    for (MiaoCover *c in covers.allValues)
        if (!c.stream || dispatch_semaphore_wait(c.ready,deadline) || c.failed) return false;
    return true;
}

extern "C" bool MiaoCoverHealthy() {
    if (@available(macOS 12.3, *)) {
        if (!enabled) return false;
        __block BOOL ok = YES;
        void (^check)(void) = ^{
            if (NSScreen.screens.count != active.count) ok = NO;
            for (NSScreen *screen in NSScreen.screens) {
                MiaoCover *c = active[screen.deviceDescription[@"NSScreenNumber"]];
                if (!c || c.failed || !c.panel.visible || !NSEqualRects(c.panel.frame,screen.frame)) ok = NO;
            }
        };
        if (NSThread.isMainThread) check(); else dispatch_sync(dispatch_get_main_queue(), check);
        return ok;
    }
    return false;
}

extern "C" bool MiaoCoverStart(const uint8_t *data, size_t len) {
    @autoreleasepool {
        if (@available(macOS 12.3, *)) {
            if (!MiaoCoverSupported() || NSThread.isMainThread) return false;
            NSImage *image = len ? coverImage(data,len) : nil;
            if (len && !image) return false;
            if (enabled) {
                if (!MiaoCoverHealthy()) return false;
                dispatch_sync(dispatch_get_main_queue(), ^{
                    for (MiaoCover *c in active.allValues) {
                        setCoverImage(c.panel, image);
                        [c.panel display];
                    }
                });
                return MiaoCoverHealthy();
            }
            NSMutableDictionary *covers = [NSMutableDictionary dictionary];
            if (!present(covers,image)) { closeCovers(covers); return false; }
            @synchronized(MiaoCover.class) { active = covers; enabled = true; }
            if (MiaoCoverHealthy()) return true;
            MiaoCoverStop();
        }
        return false;
    }
}

// 0 selects normal Quartz capture. Never fall through while a cover is visible.
extern "C" int MiaoCoverFrame(uint32_t display, uint8_t *out, size_t w, size_t h, bool first) {
    if (!enabled) return 0;
    if (@available(macOS 12.3, *)) {
        MiaoCover *c;
        @synchronized(MiaoCover.class) { c = active[@(display)]; }
        if (!c || c.failed) return -1;
        // Quartz recreates its capturer on privacy changes. A static desktop may
        // not produce another frame, so seed the replacement with the latest one.
        __attribute__((objc_precise_lifetime)) id frame;
        @synchronized(c) {
            if (!first && !c.fresh) return -1;
            frame = c.frame;
            c.fresh = NO;
        }
        if (!frame) return -1;
        CVPixelBufferRef p = (__bridge CVPixelBufferRef)frame;
        if (CVPixelBufferLockBaseAddress(p,kCVPixelBufferLock_ReadOnly)) { c.failed = YES; return -1; }
        vImage_Buffer src = {CVPixelBufferGetBaseAddress(p),CVPixelBufferGetHeight(p),
                             CVPixelBufferGetWidth(p),CVPixelBufferGetBytesPerRow(p)};
        vImage_Buffer dst = {out,h,w,w*4};
        auto err = (src.width == w && src.height == h)
            ? vImageCopyBuffer(&src,&dst,4,kvImageNoFlags)
            : vImageScale_ARGB8888(&src,&dst,nil,kvImageNoFlags);
        CVPixelBufferUnlockBaseAddress(p,kCVPixelBufferLock_ReadOnly);
        if (err) c.failed = YES;
        return err ? -1 : 1;
    }
    return -1;
}
