#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import "VCamEngine.h"
#import "VCamOverlay.h"
#import "VCamSyncServer.h"

// ============================================================================
// 1. Dynamic hooking of AVCaptureVideoDataOutputSampleBufferDelegate
// ============================================================================

static os_unfair_lock gDelegateHookLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, NSValue *> *gOriginalSampleBufferIMPs = nil;
static NSMutableDictionary<NSString *, NSValue *> *gOriginalPickerIMPs = nil;

typedef void (*CaptureSampleBufferIMP)(id, SEL, AVCaptureOutput *, CMSampleBufferRef, AVCaptureConnection *);
typedef void (*ImagePickerDidFinishIMP)(id, SEL, UIImagePickerController *, NSDictionary<UIImagePickerControllerInfoKey, id> *);

static void VCamHookedDidOutputSampleBuffer(id self,
                                            SEL _cmd,
                                            AVCaptureOutput *output,
                                            CMSampleBufferRef sampleBuffer,
                                            AVCaptureConnection *connection) {
    CaptureSampleBufferIMP origIMP = NULL;
    Class cls = [self class];
    os_unfair_lock_lock(&gDelegateHookLock);
    while (cls && !origIMP) {
        NSValue *val = gOriginalSampleBufferIMPs[NSStringFromClass(cls)];
        if (val) {
            origIMP = (CaptureSampleBufferIMP)[val pointerValue];
            break;
        }
        cls = class_getSuperclass(cls);
    }
    os_unfair_lock_unlock(&gDelegateHookLock);

    if (!origIMP) return;

    if ([[VCamEngine shared] isEnabled]) {
        CMSampleBufferRef replaced = [[VCamEngine shared] copyReplacedSampleBufferFromSampleBuffer:sampleBuffer];
        if (replaced) {
            origIMP(self, _cmd, output, replaced, connection);
            CFRelease(replaced);
            return;
        }
    }
    origIMP(self, _cmd, output, sampleBuffer, connection);
}

static void VCamInstallDelegateHookIfNeeded(id delegate) {
    if (!delegate) return;
    SEL sel = @selector(captureOutput:didOutputSampleBuffer:fromConnection:);
    if (![delegate respondsToSelector:sel]) return;

    Class cls = [delegate class];
    NSString *clsName = NSStringFromClass(cls);
    if (!clsName) return;

    os_unfair_lock_lock(&gDelegateHookLock);
    if (!gOriginalSampleBufferIMPs) {
        gOriginalSampleBufferIMPs = [NSMutableDictionary dictionary];
    }
    if (!gOriginalSampleBufferIMPs[clsName]) {
        Method m = class_getInstanceMethod(cls, sel);
        if (m) {
            IMP orig = method_getImplementation(m);
            if (orig != (IMP)VCamHookedDidOutputSampleBuffer) {
                gOriginalSampleBufferIMPs[clsName] = [NSValue valueWithPointer:(const void *)orig];
                class_replaceMethod(cls, sel, (IMP)VCamHookedDidOutputSampleBuffer, method_getTypeEncoding(m));
            }
        }
    }
    os_unfair_lock_unlock(&gDelegateHookLock);
}

static void VCamHookedPickerDidFinish(id self,
                                      SEL _cmd,
                                      UIImagePickerController *picker,
                                      NSDictionary<UIImagePickerControllerInfoKey, id> *info) {
    ImagePickerDidFinishIMP origIMP = NULL;
    Class cls = [self class];
    os_unfair_lock_lock(&gDelegateHookLock);
    while (cls && !origIMP) {
        NSValue *val = gOriginalPickerIMPs[NSStringFromClass(cls)];
        if (val) {
            origIMP = (ImagePickerDidFinishIMP)[val pointerValue];
            break;
        }
        cls = class_getSuperclass(cls);
    }
    os_unfair_lock_unlock(&gDelegateHookLock);

    if (!origIMP) return;

    if (picker.sourceType == UIImagePickerControllerSourceTypeCamera && [[VCamEngine shared] isEnabled]) {
        NSMutableDictionary *mutInfo = [info mutableCopy];
        VCamConfig *cfg = [[VCamEngine shared] activeConfig];
        if (cfg.mediaType == VCamMediaTypeImage) {
            UIImage *fakeImg = [[VCamEngine shared] currentUIImage];
            if (fakeImg) {
                mutInfo[UIImagePickerControllerOriginalImage] = fakeImg;
                mutInfo[UIImagePickerControllerEditedImage] = fakeImg;
                origIMP(self, _cmd, picker, mutInfo);
                return;
            }
        } else if (cfg.mediaType == VCamMediaTypeVideo && cfg.mediaFilePath.length > 0) {
            NSString *tmpPath = [NSTemporaryDirectory() stringByAppendingPathComponent:cfg.mediaFilePath.lastPathComponent];
            [[NSFileManager defaultManager] removeItemAtPath:tmpPath error:nil];
            if ([[NSFileManager defaultManager] copyItemAtPath:cfg.mediaFilePath toPath:tmpPath error:nil]) {
                mutInfo[UIImagePickerControllerMediaURL] = [NSURL fileURLWithPath:tmpPath];
                origIMP(self, _cmd, picker, mutInfo);
                return;
            }
        }
    }
    origIMP(self, _cmd, picker, info);
}

static void VCamInstallPickerHookIfNeeded(id delegate) {
    if (!delegate) return;
    SEL sel = @selector(imagePickerController:didFinishPickingMediaWithInfo:);
    if (![delegate respondsToSelector:sel]) return;

    Class cls = [delegate class];
    NSString *clsName = NSStringFromClass(cls);
    if (!clsName) return;

    os_unfair_lock_lock(&gDelegateHookLock);
    if (!gOriginalPickerIMPs) {
        gOriginalPickerIMPs = [NSMutableDictionary dictionary];
    }
    if (!gOriginalPickerIMPs[clsName]) {
        Method m = class_getInstanceMethod(cls, sel);
        if (m) {
            IMP orig = method_getImplementation(m);
            if (orig != (IMP)VCamHookedPickerDidFinish) {
                gOriginalPickerIMPs[clsName] = [NSValue valueWithPointer:(const void *)orig];
                class_replaceMethod(cls, sel, (IMP)VCamHookedPickerDidFinish, method_getTypeEncoding(m));
            }
        }
    }
    os_unfair_lock_unlock(&gDelegateHookLock);
}

static NSMutableDictionary<NSString *, NSValue *> *gOriginalLegacyPhotoIMPs = nil;

typedef void (*LegacyPhotoIMP)(id, SEL, AVCapturePhotoOutput *, CMSampleBufferRef, CMSampleBufferRef, AVCaptureResolvedPhotoSettings *, AVCaptureBracketedStillImageSettings *, NSError *);

static void VCamHookedLegacyPhotoCallback(id self,
                                          SEL _cmd,
                                          AVCapturePhotoOutput *output,
                                          CMSampleBufferRef photoSampleBuffer,
                                          CMSampleBufferRef previewPhotoSampleBuffer,
                                          AVCaptureResolvedPhotoSettings *resolvedSettings,
                                          AVCaptureBracketedStillImageSettings *bracketSettings,
                                          NSError *error) {
    LegacyPhotoIMP origIMP = NULL;
    Class cls = [self class];
    os_unfair_lock_lock(&gDelegateHookLock);
    while (cls && !origIMP) {
        NSValue *val = gOriginalLegacyPhotoIMPs[NSStringFromClass(cls)];
        if (val) {
            origIMP = (LegacyPhotoIMP)[val pointerValue];
            break;
        }
        cls = class_getSuperclass(cls);
    }
    os_unfair_lock_unlock(&gDelegateHookLock);
    if (!origIMP) return;

    if ([[VCamEngine shared] isEnabled] && photoSampleBuffer) {
        [[VCamEngine shared] incrementPhotoCount];
        CMSampleBufferRef repPhoto = [[VCamEngine shared] copyReplacedSampleBufferFromSampleBuffer:photoSampleBuffer];
        CMSampleBufferRef repPrev = previewPhotoSampleBuffer
            ? [[VCamEngine shared] copyReplacedSampleBufferFromSampleBuffer:previewPhotoSampleBuffer]
            : NULL;
        if (repPhoto) {
            CMSetAttachment(repPhoto, CFSTR("VCamStillImage"), kCFBooleanTrue, kCMAttachmentMode_ShouldNotPropagate);
            origIMP(self, _cmd, output, repPhoto, repPrev ?: previewPhotoSampleBuffer, resolvedSettings, bracketSettings, error);
            CFRelease(repPhoto);
            if (repPrev) CFRelease(repPrev);
            return;
        }
        if (repPrev) CFRelease(repPrev);
    }
    origIMP(self, _cmd, output, photoSampleBuffer, previewPhotoSampleBuffer, resolvedSettings, bracketSettings, error);
}

static void VCamInstallLegacyPhotoHookIfNeeded(id delegate) {
    if (!delegate) return;
    SEL sel = @selector(captureOutput:didFinishProcessingPhotoSampleBuffer:previewPhotoSampleBuffer:resolvedSettings:bracketSettings:error:);
    if (![delegate respondsToSelector:sel]) return;

    Class cls = [delegate class];
    NSString *clsName = NSStringFromClass(cls);
    if (!clsName) return;

    os_unfair_lock_lock(&gDelegateHookLock);
    if (!gOriginalLegacyPhotoIMPs) {
        gOriginalLegacyPhotoIMPs = [NSMutableDictionary dictionary];
    }
    if (!gOriginalLegacyPhotoIMPs[clsName]) {
        Method m = class_getInstanceMethod(cls, sel);
        if (m) {
            IMP orig = method_getImplementation(m);
            if (orig != (IMP)VCamHookedLegacyPhotoCallback) {
                gOriginalLegacyPhotoIMPs[clsName] = [NSValue valueWithPointer:(const void *)orig];
                class_replaceMethod(cls, sel, (IMP)VCamHookedLegacyPhotoCallback, method_getTypeEncoding(m));
            }
        }
    }
    os_unfair_lock_unlock(&gDelegateHookLock);
}

@interface VCamDelegateProxy : NSObject <AVCaptureVideoDataOutputSampleBufferDelegate>
@property (nonatomic, weak) id<AVCaptureVideoDataOutputSampleBufferDelegate> target;
@end

@implementation VCamDelegateProxy
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection {
    id<AVCaptureVideoDataOutputSampleBufferDelegate> tgt = self.target;
    if (!tgt) return;
    if ([[VCamEngine shared] isEnabled]) {
        CMSampleBufferRef rep = [[VCamEngine shared] copyReplacedSampleBufferFromSampleBuffer:sampleBuffer];
        if (rep) {
            [tgt captureOutput:output didOutputSampleBuffer:rep fromConnection:connection];
            CFRelease(rep);
            return;
        }
    }
    [tgt captureOutput:output didOutputSampleBuffer:sampleBuffer fromConnection:connection];
}
- (void)captureOutput:(AVCaptureOutput *)output didDropSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection {
    id<AVCaptureVideoDataOutputSampleBufferDelegate> tgt = self.target;
    if ([tgt respondsToSelector:@selector(captureOutput:didDropSampleBuffer:fromConnection:)]) {
        [tgt captureOutput:output didDropSampleBuffer:sampleBuffer fromConnection:connection];
    }
}
@end

static const void *kVCamDelegateProxyKey = &kVCamDelegateProxyKey;

static id<AVCaptureVideoDataOutputSampleBufferDelegate> VCamInstallDelegateHookIfNeeded(id delegate) {
    if (!delegate) return nil;
    SEL sel = @selector(captureOutput:didOutputSampleBuffer:fromConnection:);
    if (![delegate respondsToSelector:sel]) return delegate;

    id target = delegate;
    for (int hop = 0; hop < 4; hop++) {
        Class cls = [target class];
        if (class_getInstanceMethod(cls, sel)) {
            break;
        }
        if ([target respondsToSelector:@selector(forwardingTargetForSelector:)]) {
            id nextTarget = [target forwardingTargetForSelector:sel];
            if (nextTarget && nextTarget != target) {
                target = nextTarget;
                continue;
            }
        }
        break;
    }

    Class cls = [target class];
    NSString *clsName = NSStringFromClass(cls);
    Method m = clsName ? class_getInstanceMethod(cls, sel) : NULL;
    if (m) {
        os_unfair_lock_lock(&gDelegateHookLock);
        if (!gOriginalSampleBufferIMPs) {
            gOriginalSampleBufferIMPs = [NSMutableDictionary dictionary];
        }
        if (!gOriginalSampleBufferIMPs[clsName]) {
            IMP orig = method_getImplementation(m);
            if (orig != (IMP)VCamHookedDidOutputSampleBuffer) {
                gOriginalSampleBufferIMPs[clsName] = [NSValue valueWithPointer:(const void *)orig];
                class_replaceMethod(cls, sel, (IMP)VCamHookedDidOutputSampleBuffer, method_getTypeEncoding(m));
            }
        }
        os_unfair_lock_unlock(&gDelegateHookLock);
        return delegate;
    }

    // Fallback proxy wrapper for NSProxy / forwardInvocation: delegates
    VCamDelegateProxy *proxy = [[VCamDelegateProxy alloc] init];
    proxy.target = (id<AVCaptureVideoDataOutputSampleBufferDelegate>)delegate;
    objc_setAssociatedObject(delegate, kVCamDelegateProxyKey, proxy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return proxy;
}

%hook AVCaptureVideoDataOutput

- (void)setSampleBufferDelegate:(id<AVCaptureVideoDataOutputSampleBufferDelegate>)sampleBufferDelegate
                          queue:(dispatch_queue_t)sampleBufferCallbackQueue {
    id<AVCaptureVideoDataOutputSampleBufferDelegate> wrapped = VCamInstallDelegateHookIfNeeded(sampleBufferDelegate);
    %orig(wrapped, sampleBufferCallbackQueue);
}

- (void)setVideoSettings:(NSDictionary<NSString *, id> *)videoSettings {
    if (videoSettings) {
        id fmtObj = videoSettings[(id)kCVPixelBufferPixelFormatTypeKey];
        if ([fmtObj isKindOfClass:[NSNumber class]]) {
            OSType fmt = [(NSNumber *)fmtObj unsignedIntValue];
            if (fmt != kCVPixelFormatType_32BGRA &&
                fmt != kCVPixelFormatType_420YpCbCr8BiPlanarFullRange &&
                fmt != kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) {
                NSMutableDictionary *mut = [videoSettings mutableCopy];
                mut[(id)kCVPixelBufferPixelFormatTypeKey] = @(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange);
                %orig(mut);
                return;
            }
        }
    }
    %orig;
}

%end

static const void *kVCamSyncedSampleKey = &kVCamSyncedSampleKey;

%hook AVCaptureSynchronizedSampleBufferData

- (CMSampleBufferRef)sampleBuffer {
    CMSampleBufferRef orig = %orig;
    if (orig && [[VCamEngine shared] isEnabled]) {
        CMFormatDescriptionRef fd = CMSampleBufferGetFormatDescription(orig);
        if (fd && CMFormatDescriptionGetMediaType(fd) == kCMMediaType_Video) {
            CMSampleBufferRef cached = (__bridge CMSampleBufferRef)objc_getAssociatedObject(self, kVCamSyncedSampleKey);
            if (!cached) {
                cached = [[VCamEngine shared] copyReplacedSampleBufferFromSampleBuffer:orig];
                if (cached) {
                    objc_setAssociatedObject(self, kVCamSyncedSampleKey, CFBridgingRelease(cached), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    return cached;
                }
            } else {
                return cached;
            }
        }
    }
    return orig;
}

%end

%hook AVSampleBufferDisplayLayer

- (void)enqueueSampleBuffer:(CMSampleBufferRef)sampleBuffer {
    if (sampleBuffer && [[VCamEngine shared] isEnabled]) {
        CMFormatDescriptionRef fd = CMSampleBufferGetFormatDescription(sampleBuffer);
        if (fd && CMFormatDescriptionGetMediaType(fd) == kCMMediaType_Video) {
            CMSampleBufferRef rep = [[VCamEngine shared] copyReplacedSampleBufferFromSampleBuffer:sampleBuffer];
            if (rep) {
                %orig(rep);
                CFRelease(rep);
                return;
            }
        }
    }
    %orig;
}

%end

%hook AVCaptureSession

- (void)startRunning {
    [[VCamEngine shared] syncAndReloadAsync];
    for (AVCaptureOutput *out in self.outputs) {
        if ([out isKindOfClass:[AVCaptureVideoDataOutput class]]) {
            AVCaptureVideoDataOutput *vOut = (AVCaptureVideoDataOutput *)out;
            id<AVCaptureVideoDataOutputSampleBufferDelegate> origDel = vOut.sampleBufferDelegate;
            if (origDel && ![origDel isKindOfClass:[VCamDelegateProxy class]]) {
                id<AVCaptureVideoDataOutputSampleBufferDelegate> wrapped = VCamInstallDelegateHookIfNeeded(origDel);
                if (wrapped && wrapped != origDel) {
                    [vOut setSampleBufferDelegate:wrapped queue:vOut.sampleBufferCallbackQueue];
                }
            }
        }
    }
    %orig;
}

%end

%hook UIImagePickerController

- (void)setDelegate:(id<UINavigationControllerDelegate, UIImagePickerControllerDelegate>)delegate {
    VCamInstallPickerHookIfNeeded(delegate);
    %orig;
}

%end

// ============================================================================
// 2. AVCapturePhoto replacement (still photo capture)
// ============================================================================

static const void *kVCamPhotoPBKey = &kVCamPhotoPBKey;
static const void *kVCamPhotoCGKey = &kVCamPhotoCGKey;

%hook AVCapturePhotoOutput

- (void)capturePhotoWithSettings:(AVCapturePhotoSettings *)settings delegate:(id<AVCapturePhotoCaptureDelegate>)delegate {
    VCamInstallLegacyPhotoHookIfNeeded(delegate);
    %orig;
}

%end

%hook AVCaptureStillImageOutput

- (void)captureStillImageAsynchronouslyFromConnection:(AVCaptureConnection *)connection
                                    completionHandler:(void (^)(CMSampleBufferRef imageDataSampleBuffer, NSError *error))handler {
    if (!handler) {
        %orig;
        return;
    }
    void (^wrapped)(CMSampleBufferRef, NSError *) = ^(CMSampleBufferRef buf, NSError *err) {
        if (buf && [[VCamEngine shared] isEnabled]) {
            [[VCamEngine shared] incrementPhotoCount];
            CMSetAttachment(buf, CFSTR("VCamStillImage"), kCFBooleanTrue, kCMAttachmentMode_ShouldNotPropagate);
        }
        handler(buf, err);
    };
    %orig(connection, wrapped);
}

+ (NSData *)jpegStillImageNSDataRepresentation:(CMSampleBufferRef)jpegSampleBuffer {
    if ([[VCamEngine shared] isEnabled]) {
        NSData *jpg = [[VCamEngine shared] currentJPEGDataWithQuality:0.95];
        if (jpg) return jpg;
    }
    return %orig;
}

%end

%hook AVCapturePhoto

- (NSData *)fileDataRepresentation {
    if ([[VCamEngine shared] isEnabled]) {
        [[VCamEngine shared] incrementPhotoCount];
        NSData *jpg = [[VCamEngine shared] currentJPEGDataWithQuality:0.95];
        if (jpg) return jpg;
    }
    return %orig;
}

- (NSData *)fileDataRepresentationWithCustomizer:(id)customizer {
    if ([[VCamEngine shared] isEnabled]) {
        [[VCamEngine shared] incrementPhotoCount];
        NSData *jpg = [[VCamEngine shared] currentJPEGDataWithQuality:0.95];
        if (jpg) return jpg;
    }
    return %orig;
}

- (CVPixelBufferRef)pixelBuffer {
    if ([[VCamEngine shared] isEnabled]) {
        CVPixelBufferRef orig = %orig;
        size_t w = orig ? CVPixelBufferGetWidth(orig) : 0;
        size_t h = orig ? CVPixelBufferGetHeight(orig) : 0;
        CVPixelBufferRef fake = [[VCamEngine shared] copyCurrentBGRAPixelBufferForWidth:w height:h];
        if (fake) {
            objc_setAssociatedObject(self, kVCamPhotoPBKey, CFBridgingRelease(fake), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return fake;
        }
    }
    return %orig;
}

- (CGImageRef)CGImageRepresentation {
    if ([[VCamEngine shared] isEnabled]) {
        CGImageRef fake = [[VCamEngine shared] copyCurrentCGImageForSize:CGSizeZero];
        if (fake) {
            objc_setAssociatedObject(self, kVCamPhotoCGKey, CFBridgingRelease(fake), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return fake;
        }
    }
    return %orig;
}

- (CGImageRef)previewCGImageRepresentation {
    if ([[VCamEngine shared] isEnabled]) {
        CGImageRef fake = [[VCamEngine shared] copyCurrentCGImageForSize:CGSizeZero];
        if (fake) {
            objc_setAssociatedObject(self, kVCamPhotoCGKey, CFBridgingRelease(fake), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return fake;
        }
    }
    return %orig;
}

%end

// ============================================================================
// 3. AVCaptureVideoPreviewLayer live preview overlay
// ============================================================================

@interface VCamPreviewCoordinator : NSObject
+ (instancetype)shared;
- (void)registerPreviewLayer:(AVCaptureVideoPreviewLayer *)layer;
@end

@implementation VCamPreviewCoordinator {
    NSHashTable<AVCaptureVideoPreviewLayer *> *_layers;
    CADisplayLink *_displayLink;
}

+ (instancetype)shared {
    static VCamPreviewCoordinator *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[VCamPreviewCoordinator alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _layers = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (void)registerPreviewLayer:(AVCaptureVideoPreviewLayer *)layer {
    if (!layer) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![_layers containsObject:layer]) {
            [_layers addObject:layer];
        }
        [self ensureOverlaySublayerOn:layer];
        if (!_displayLink) {
            _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
            _displayLink.preferredFramesPerSecond = 30;
            [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        }
    });
}

- (CALayer *)ensureOverlaySublayerOn:(AVCaptureVideoPreviewLayer *)preview {
    static const void *kOverlayLayerKey = &kOverlayLayerKey;
    CALayer *overlay = objc_getAssociatedObject(preview, kOverlayLayerKey);
    if (!overlay) {
        overlay = [CALayer layer];
        overlay.hidden = YES;
        overlay.masksToBounds = YES;
        overlay.zPosition = 99999.0;
        [preview addSublayer:overlay];
        objc_setAssociatedObject(preview, kOverlayLayerKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    overlay.frame = preview.bounds;
    overlay.zPosition = 99999.0;
    if ([preview.videoGravity isEqualToString:AVLayerVideoGravityResizeAspect]) {
        overlay.contentsGravity = kCAGravityResizeAspect;
    } else if ([preview.videoGravity isEqualToString:AVLayerVideoGravityResize]) {
        overlay.contentsGravity = kCAGravityResize;
    } else {
        overlay.contentsGravity = kCAGravityResizeAspectFill;
    }
    return overlay;
}

- (void)tick {
    NSArray<AVCaptureVideoPreviewLayer *> *all = _layers.allObjects;
    if (all.count == 0) {
        [_displayLink invalidate];
        _displayLink = nil;
        return;
    }

    BOOL enabled = [[VCamEngine shared] isEnabled];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (AVCaptureVideoPreviewLayer *preview in all) {
        CALayer *overlay = [self ensureOverlaySublayerOn:preview];
        if (enabled && preview.bounds.size.width > 1 && preview.bounds.size.height > 1) {
            CGFloat aspect = preview.bounds.size.width / preview.bounds.size.height;
            CGFloat maxH = 720.0;
            CGFloat w = round(maxH * aspect);
            if (w > 720.0) {
                w = 720.0;
                maxH = round(720.0 / MAX(0.1, aspect));
            }
            CGSize sz = CGSizeMake(MAX(64.0, w), MAX(64.0, maxH));
            CGImageRef frame = [[VCamEngine shared] copyLatestPreviewCGImageForSize:sz];
            if (frame) {
                overlay.hidden = NO;
                overlay.contents = (__bridge id)frame;
                if (overlay.superlayer == preview && preview.sublayers.lastObject != overlay) {
                    [preview addSublayer:overlay];
                }
                CGImageRelease(frame);
            } else {
                overlay.hidden = YES;
                overlay.contents = nil;
            }
        } else {
            overlay.hidden = YES;
            overlay.contents = nil;
        }
    }
    [CATransaction commit];
}

@end

%hook AVCaptureVideoPreviewLayer

- (instancetype)init {
    self = %orig;
    if (self) {
        [[VCamPreviewCoordinator shared] registerPreviewLayer:self];
    }
    return self;
}

- (instancetype)initWithSession:(AVCaptureSession *)session {
    self = %orig;
    if (self) {
        [[VCamPreviewCoordinator shared] registerPreviewLayer:self];
    }
    return self;
}

- (void)setSession:(AVCaptureSession *)session {
    %orig;
    [[VCamPreviewCoordinator shared] registerPreviewLayer:self];
}

- (void)setSessionWithNoConnection:(AVCaptureSession *)session {
    %orig;
    [[VCamPreviewCoordinator shared] registerPreviewLayer:self];
}

- (void)layoutSublayers {
    %orig;
    [[VCamPreviewCoordinator shared] registerPreviewLayer:self];
}

%end

// ============================================================================
// 4. Attach floating control button on SpringBoard & app windows
// ============================================================================

%hook UIWindow

- (void)makeKeyAndVisible {
    %orig;
    [[VCamOverlayManager shared] attachToWindowIfNeeded:self];
}

- (void)becomeKeyWindow {
    %orig;
    [[VCamOverlayManager shared] attachToWindowIfNeeded:self];
}

- (void)setRootViewController:(UIViewController *)rootViewController {
    %orig;
    [[VCamOverlayManager shared] attachToWindowIfNeeded:self];
}

%end

static void VCamDarwinBadgeCallback(CFNotificationCenterRef center,
                                    void *observer,
                                    CFNotificationName name,
                                    const void *object,
                                    CFDictionaryRef userInfo) {
    [[VCamOverlayManager shared] refreshButtonBadge];
}

%ctor {
    @autoreleasepool {
        VCamStartSyncServerIfSpringBoard();
        [VCamEngine shared];

        NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
        if ([bid isEqualToString:@"com.apple.springboard"]) {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            NULL,
                                            VCamDarwinBadgeCallback,
                                            CFSTR("com.vcamhide.configChanged"),
                                            NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);

            [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                              object:nil
                                                               queue:[NSOperationQueue mainQueue]
                                                          usingBlock:^(NSNotification *note) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [[VCamOverlayManager shared] attachSpringBoardOverlayIfNeeded];
                });
            }];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[VCamOverlayManager shared] attachSpringBoardOverlayIfNeeded];
            });
        } else {
            [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                              object:nil
                                                               queue:[NSOperationQueue mainQueue]
                                                          usingBlock:^(NSNotification *note) {
                for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
                    if ([s isKindOfClass:[UIWindowScene class]]) {
                        UIWindowScene *ws = (UIWindowScene *)s;
                        for (UIWindow *w in ws.windows) {
                            if (w.isKeyWindow && w.rootViewController) {
                                [[VCamOverlayManager shared] attachToWindowIfNeeded:w];
                                break;
                            }
                        }
                    }
                }
            }];
        }
    }
}
