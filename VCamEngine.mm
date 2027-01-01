#import "VCamEngine.h"
#import "VCamSyncServer.h"
#import <ImageIO/ImageIO.h>
#import <os/lock.h>
#import <math.h>
#import <algorithm>

static inline uint8_t clampU8(int v) {
    return (uint8_t)(v < 0 ? 0 : (v > 255 ? 255 : v));
}

static void VCamConvertBGRAtoNV12(CVPixelBufferRef srcBGRA, CVPixelBufferRef dstNV12, BOOL fullRange) {
    CVPixelBufferLockBaseAddress(srcBGRA, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferLockBaseAddress(dstNV12, 0);

    size_t width = CVPixelBufferGetWidth(dstNV12);
    size_t height = CVPixelBufferGetHeight(dstNV12);
    size_t srcStride = CVPixelBufferGetBytesPerRow(srcBGRA);
    const uint8_t *srcBase = (const uint8_t *)CVPixelBufferGetBaseAddress(srcBGRA);

    uint8_t *yBase = (uint8_t *)CVPixelBufferGetBaseAddressOfPlane(dstNV12, 0);
    size_t yStride = CVPixelBufferGetBytesPerRowOfPlane(dstNV12, 0);
    uint8_t *uvBase = (uint8_t *)CVPixelBufferGetBaseAddressOfPlane(dstNV12, 1);
    size_t uvStride = CVPixelBufferGetBytesPerRowOfPlane(dstNV12, 1);

    if (srcBase && yBase && uvBase) {
        for (size_t y = 0; y < height; y++) {
            const uint8_t *srcRow = srcBase + y * srcStride;
            uint8_t *yRow = yBase + y * yStride;
            bool isEvenRow = (y % 2 == 0) && (y / 2 < (height + 1) / 2);
            uint8_t *uvRow = isEvenRow ? (uvBase + (y / 2) * uvStride) : nullptr;

            for (size_t x = 0; x < width; x++) {
                const uint8_t *px = srcRow + x * 4;
                int b = px[0];
                int g = px[1];
                int r = px[2];

                if (fullRange) {
                    int yVal = (77 * r + 150 * g + 29 * b + 128) >> 8;
                    yRow[x] = clampU8(yVal);
                    if (uvRow && (x % 2 == 0) && (x + 1 < width)) {
                        int uVal = ((-43 * r - 85 * g + 128 * b + 128) >> 8) + 128;
                        int vVal = ((128 * r - 107 * g - 21 * b + 128) >> 8) + 128;
                        uvRow[x]     = clampU8(uVal);
                        uvRow[x + 1] = clampU8(vVal);
                    }
                } else {
                    int yVal = ((66 * r + 129 * g + 25 * b + 128) >> 8) + 16;
                    yRow[x] = clampU8(yVal);
                    if (uvRow && (x % 2 == 0) && (x + 1 < width)) {
                        int uVal = ((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128;
                        int vVal = ((112 * r - 94 * g - 18 * b + 128) >> 8) + 128;
                        uvRow[x]     = clampU8(uVal);
                        uvRow[x + 1] = clampU8(vVal);
                    }
                }
            }
        }
    }

    CVPixelBufferUnlockBaseAddress(dstNV12, 0);
    CVPixelBufferUnlockBaseAddress(srcBGRA, kCVPixelBufferLock_ReadOnly);
}

static CGImagePropertyOrientation VCamCGImageOrientationFromUIImageOrientation(UIImageOrientation o) {
    switch (o) {
        case UIImageOrientationUp:            return kCGImagePropertyOrientationUp;
        case UIImageOrientationDown:          return kCGImagePropertyOrientationDown;
        case UIImageOrientationLeft:          return kCGImagePropertyOrientationLeft;
        case UIImageOrientationRight:         return kCGImagePropertyOrientationRight;
        case UIImageOrientationUpMirrored:    return kCGImagePropertyOrientationUpMirrored;
        case UIImageOrientationDownMirrored:  return kCGImagePropertyOrientationDownMirrored;
        case UIImageOrientationLeftMirrored:  return kCGImagePropertyOrientationLeftMirrored;
        case UIImageOrientationRightMirrored: return kCGImagePropertyOrientationRightMirrored;
    }
    return kCGImagePropertyOrientationUp;
}

static void VCamDarwinConfigChangedCallback(CFNotificationCenterRef center,
                                            void *observer,
                                            CFNotificationName name,
                                            const void *object,
                                            CFDictionaryRef userInfo) {
    [[VCamEngine shared] syncAndReloadAsync];
}

@implementation VCamEngine {
    os_unfair_lock _lock;
    VCamConfig *_config;
    CIContext *_ciContext;
    CGColorSpaceRef _srgbColorSpace;

    CIImage *_staticImage;
    CVPixelBufferRef _latestVideoPixelBuffer;
    CGAffineTransform _videoPreferredTransform;

    dispatch_queue_t _decoderQueue;
    dispatch_source_t _decoderTimer;
    AVURLAsset *_videoAsset;
    AVAssetTrack *_videoTrack;
    AVAssetReader *_assetReader;
    AVAssetReaderTrackOutput *_trackOutput;
    BOOL _videoLoopActive;

    CVPixelBufferPoolRef _bgraPool;
    size_t _bgraPoolW;
    size_t _bgraPoolH;

    CVPixelBufferPoolRef _outPool;
    size_t _outPoolW;
    size_t _outPoolH;
    OSType _outPoolFmt;
    CGImageRef _cachedStaticCGImage;
    CGSize _cachedStaticCGSize;

    NSString *_activeVideoPath;
    dispatch_queue_t _previewQueue;
    CGImageRef _latestPreviewCG;
    CGSize _latestPreviewSize;
    BOOL _previewRenderInFlight;
    BOOL _previewDirty;
    uint64_t _replacedFrameCount;
    uint64_t _replacedPhotoCount;
}

+ (instancetype)shared {
    static VCamEngine *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[VCamEngine alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _lock = OS_UNFAIR_LOCK_INIT;
        _ciContext = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @NO}];
        _srgbColorSpace = CGColorSpaceCreateDeviceRGB();
        _decoderQueue = dispatch_queue_create("com.vcamhide.decoder", DISPATCH_QUEUE_SERIAL);
        _previewQueue = dispatch_queue_create("com.vcamhide.preview", DISPATCH_QUEUE_SERIAL);
        _videoPreferredTransform = CGAffineTransformIdentity;

        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        (__bridge const void *)self,
                                        VCamDarwinConfigChangedCallback,
                                        CFSTR("com.vcamhide.configChanged"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        [self reloadConfig];
        [self syncAndReloadAsync];
    }
    return self;
}

- (void)dealloc {
    [self stopVideoDecoder];
    if (_latestVideoPixelBuffer) {
        CVPixelBufferRelease(_latestVideoPixelBuffer);
        _latestVideoPixelBuffer = NULL;
    }
    if (_bgraPool) CVPixelBufferPoolRelease(_bgraPool);
    if (_outPool) CVPixelBufferPoolRelease(_outPool);
    if (_cachedStaticCGImage) CGImageRelease(_cachedStaticCGImage);
    if (_latestPreviewCG) CGImageRelease(_latestPreviewCG);
    if (_srgbColorSpace) CGColorSpaceRelease(_srgbColorSpace);
}

- (BOOL)isEnabled {
    os_unfair_lock_lock(&_lock);
    BOOL enabled = _config.enabled && _config.mediaType != VCamMediaTypeNone && _config.mediaFilePath.length > 0;
    os_unfair_lock_unlock(&_lock);
    return enabled;
}

- (VCamConfig *)activeConfig {
    os_unfair_lock_lock(&_lock);
    VCamConfig *cfg = _config;
    os_unfair_lock_unlock(&_lock);
    return cfg;
}

- (uint64_t)replacedFrameCount {
    os_unfair_lock_lock(&_lock);
    uint64_t c = _replacedFrameCount;
    os_unfair_lock_unlock(&_lock);
    return c;
}

- (uint64_t)replacedPhotoCount {
    os_unfair_lock_lock(&_lock);
    uint64_t c = _replacedPhotoCount;
    os_unfair_lock_unlock(&_lock);
    return c;
}

- (void)incrementPhotoCount {
    os_unfair_lock_lock(&_lock);
    _replacedPhotoCount++;
    os_unfair_lock_unlock(&_lock);
}

- (void)syncAndReloadAsync {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL synced = VCamSyncFromServerToLocalIfNewer();
        VCamConfig *latest = VCamLoadEffectiveConfig();
        dispatch_async(dispatch_get_main_queue(), ^{
            os_unfair_lock_lock(&_lock);
            NSTimeInterval curTs = _config ? _config.updatedAt : -1;
            BOOL curEn = _config ? _config.enabled : NO;
            os_unfair_lock_unlock(&_lock);
            if (synced || latest.updatedAt != curTs || latest.enabled != curEn) {
                [self reloadConfig];
            }
        });
    });
}

- (void)reloadConfig {
    VCamConfig *newCfg = VCamLoadEffectiveConfig();

    BOOL keepRunningVideo = NO;
    os_unfair_lock_lock(&_lock);
    if (newCfg.enabled &&
        newCfg.mediaType == VCamMediaTypeVideo &&
        newCfg.mediaFilePath.length > 0 &&
        _videoLoopActive &&
        [_activeVideoPath isEqualToString:newCfg.mediaFilePath]) {
        keepRunningVideo = YES;
        _config = newCfg;
        _previewDirty = YES;
    }
    os_unfair_lock_unlock(&_lock);
    if (keepRunningVideo) {
        return;
    }

    [self stopVideoDecoder];

    os_unfair_lock_lock(&_lock);
    _config = newCfg;
    _staticImage = nil;
    _activeVideoPath = nil;
    if (_latestVideoPixelBuffer) {
        CVPixelBufferRelease(_latestVideoPixelBuffer);
        _latestVideoPixelBuffer = NULL;
    }
    if (_cachedStaticCGImage) {
        CGImageRelease(_cachedStaticCGImage);
        _cachedStaticCGImage = NULL;
    }
    if (_latestPreviewCG) {
        CGImageRelease(_latestPreviewCG);
        _latestPreviewCG = NULL;
    }
    _cachedStaticCGSize = CGSizeZero;
    _latestPreviewSize = CGSizeZero;
    _previewDirty = YES;
    _videoPreferredTransform = CGAffineTransformIdentity;
    os_unfair_lock_unlock(&_lock);

    if (!newCfg.enabled || newCfg.mediaFilePath.length == 0) {
        return;
    }

    if (newCfg.mediaType == VCamMediaTypeImage) {
        NSString *imgPath = newCfg.mediaFilePath;
        dispatch_async(_previewQueue, ^{
            UIImage *img = [UIImage imageWithContentsOfFile:imgPath];
            if (img && img.CGImage) {
                CGImagePropertyOrientation cgOrient = VCamCGImageOrientationFromUIImageOrientation(img.imageOrientation);
                CIImage *ci = [CIImage imageWithCGImage:img.CGImage];
                ci = [ci imageByApplyingCGOrientation:cgOrient];
                CGRect ext = ci.extent;
                if (!CGRectIsEmpty(ext)) {
                    ci = [ci imageByApplyingTransform:CGAffineTransformMakeTranslation(-ext.origin.x, -ext.origin.y)];
                }
                os_unfair_lock_lock(&_lock);
                if ([_config.mediaFilePath isEqualToString:imgPath]) {
                    _staticImage = ci;
                    _previewDirty = YES;
                }
                os_unfair_lock_unlock(&_lock);
            }
        });
    } else if (newCfg.mediaType == VCamMediaTypeVideo) {
        os_unfair_lock_lock(&_lock);
        _activeVideoPath = [newCfg.mediaFilePath copy];
        os_unfair_lock_unlock(&_lock);
        [self startVideoDecoderWithPath:newCfg.mediaFilePath];
    }
}

- (void)stopVideoDecoder {
    dispatch_sync(_decoderQueue, ^{
        _videoLoopActive = NO;
        if (_decoderTimer) {
            dispatch_source_cancel(_decoderTimer);
            _decoderTimer = nil;
        }
        if (_assetReader) {
            [_assetReader cancelReading];
            _assetReader = nil;
        }
        _trackOutput = nil;
        _videoTrack = nil;
        _videoAsset = nil;
    });
}

- (BOOL)recreateReaderLocked {
    if (!_videoAsset || !_videoTrack) return NO;
    if (_assetReader) {
        [_assetReader cancelReading];
        _assetReader = nil;
    }
    NSError *err = nil;
    _assetReader = [AVAssetReader assetReaderWithAsset:_videoAsset error:&err];
    if (!_assetReader || err) return NO;

    NSDictionary *settings = @{
        (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)
    };
    _trackOutput = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:_videoTrack outputSettings:settings];
    _trackOutput.alwaysCopiesSampleData = NO;
    if ([_assetReader canAddOutput:_trackOutput]) {
        [_assetReader addOutput:_trackOutput];
    } else {
        return NO;
    }
    return [_assetReader startReading];
}

- (void)decodeNextFrameOnDecoderQueue {
    if (!_videoLoopActive) return;

    if (!_assetReader || _assetReader.status != AVAssetReaderStatusReading) {
        if (![self recreateReaderLocked]) return;
    }

    CMSampleBufferRef sample = [_trackOutput copyNextSampleBuffer];
    if (!sample) {
        if (_assetReader.status == AVAssetReaderStatusCompleted || _assetReader.status == AVAssetReaderStatusFailed) {
            if ([self recreateReaderLocked]) {
                sample = [_trackOutput copyNextSampleBuffer];
            }
        }
    }

    if (sample) {
        CVPixelBufferRef pb = CMSampleBufferGetImageBuffer(sample);
        if (pb) {
            CVPixelBufferRetain(pb);
            os_unfair_lock_lock(&_lock);
            if (_latestVideoPixelBuffer) {
                CVPixelBufferRelease(_latestVideoPixelBuffer);
            }
            _latestVideoPixelBuffer = pb;
            _previewDirty = YES;
            os_unfair_lock_unlock(&_lock);
        }
        CFRelease(sample);
    }
}

- (void)startVideoDecoderWithPath:(NSString *)path {
    NSURL *url = [NSURL fileURLWithPath:path];
    dispatch_async(_decoderQueue, ^{
        _videoAsset = [AVURLAsset URLAssetWithURL:url options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @NO}];
        NSArray<AVAssetTrack *> *tracks = [_videoAsset tracksWithMediaType:AVMediaTypeVideo];
        _videoTrack = tracks.firstObject;
        if (!_videoTrack) return;

        CGAffineTransform pref = _videoTrack.preferredTransform;
        float fps = _videoTrack.nominalFrameRate;
        if (fps < 10.0f || fps > 60.0f) fps = 30.0f;

        os_unfair_lock_lock(&_lock);
        _videoPreferredTransform = pref;
        os_unfair_lock_unlock(&_lock);

        _videoLoopActive = YES;
        if (![self recreateReaderLocked]) return;

        [self decodeNextFrameOnDecoderQueue];

        uint64_t intervalNs = (uint64_t)(NSEC_PER_SEC / fps);
        _decoderTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _decoderQueue);
        dispatch_source_set_timer(_decoderTimer,
                                  dispatch_time(DISPATCH_TIME_NOW, intervalNs),
                                  intervalNs,
                                  intervalNs / 4);
        __weak __typeof__(self) weakSelf = self;
        dispatch_source_set_event_handler(_decoderTimer, ^{
            [weakSelf decodeNextFrameOnDecoderQueue];
        });
        dispatch_resume(_decoderTimer);
    });
}

- (nullable CIImage *)copyRawSourceCIImageWithConfig:(VCamConfig * _Nullable * _Nullable)outCfg {
    os_unfair_lock_lock(&_lock);
    VCamConfig *cfg = _config;
    CIImage *result = nil;

    if (cfg && cfg.enabled) {
        if (cfg.mediaType == VCamMediaTypeImage && _staticImage) {
            result = _staticImage;
        } else if (cfg.mediaType == VCamMediaTypeVideo && _latestVideoPixelBuffer) {
            CIImage *raw = [CIImage imageWithCVPixelBuffer:_latestVideoPixelBuffer];
            if (!CGAffineTransformIsIdentity(_videoPreferredTransform)) {
                raw = [raw imageByApplyingTransform:_videoPreferredTransform];
                CGRect ext = raw.extent;
                if (!CGRectIsEmpty(ext)) {
                    raw = [raw imageByApplyingTransform:CGAffineTransformMakeTranslation(-ext.origin.x, -ext.origin.y)];
                }
            }
            result = raw;
        }
    }
    if (outCfg) *outCfg = cfg;
    os_unfair_lock_unlock(&_lock);
    return result;
}

- (CIImage *)transformImage:(CIImage *)img toSize:(CGSize)targetSize config:(VCamConfig *)cfg {
    if (!img || targetSize.width <= 0 || targetSize.height <= 0) return img;

    NSInteger deg = ((cfg.rotationDegrees % 360) + 360) % 360;
    if (deg != 0) {
        CGFloat rad = -(CGFloat)deg * M_PI / 180.0;
        img = [img imageByApplyingTransform:CGAffineTransformMakeRotation(rad)];
        CGRect ext = img.extent;
        img = [img imageByApplyingTransform:CGAffineTransformMakeTranslation(-ext.origin.x, -ext.origin.y)];
    }

    if (cfg.mirrored) {
        CGRect ext = img.extent;
        CGAffineTransform flip = CGAffineTransformMakeScale(-1.0, 1.0);
        flip = CGAffineTransformTranslate(flip, -ext.size.width, 0);
        img = [img imageByApplyingTransform:flip];
        CGRect newExt = img.extent;
        img = [img imageByApplyingTransform:CGAffineTransformMakeTranslation(-newExt.origin.x, -newExt.origin.y)];
    }

    CGRect srcExt = img.extent;
    if (srcExt.size.width <= 0 || srcExt.size.height <= 0) return img;

    CGFloat scaleX = targetSize.width / srcExt.size.width;
    CGFloat scaleY = targetSize.height / srcExt.size.height;
    CGFloat baseScale = (cfg.fitMode == VCamFitModeAspectFit) ? MIN(scaleX, scaleY) : MAX(scaleX, scaleY);
    CGFloat zoom = (cfg.zoomScale >= 0.2 && cfg.zoomScale <= 5.0) ? cfg.zoomScale : 1.0;
    CGFloat scale = baseScale * zoom;

    CGFloat scaledW = srcExt.size.width * scale;
    CGFloat scaledH = srcExt.size.height * scale;
    CGFloat tx = (targetSize.width - scaledW) * 0.5 + cfg.offsetX * (targetSize.width * 0.5);
    CGFloat ty = (targetSize.height - scaledH) * 0.5 + cfg.offsetY * (targetSize.height * 0.5);

    CGAffineTransform scaleTrans = CGAffineTransformMakeScale(scale, scale);
    img = [img imageByApplyingTransform:scaleTrans];
    CGRect postScale = img.extent;
    img = [img imageByApplyingTransform:CGAffineTransformMakeTranslation(tx - postScale.origin.x, ty - postScale.origin.y)];

    CIImage *bg = [CIImage imageWithColor:[CIColor blackColor]];
    bg = [bg imageByCroppingToRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
    CIImage *composited = [img imageByCompositingOverImage:bg];
    return [composited imageByCroppingToRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
}

- (CVPixelBufferPoolRef)poolForBGRADimensions:(size_t)w height:(size_t)h {
    if (_bgraPool && _bgraPoolW == w && _bgraPoolH == h) {
        return _bgraPool;
    }
    if (_bgraPool) {
        CVPixelBufferPoolRelease(_bgraPool);
        _bgraPool = NULL;
    }
    NSDictionary *attrs = @{
        (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
        (id)kCVPixelBufferWidthKey: @(w),
        (id)kCVPixelBufferHeightKey: @(h),
        (id)kCVPixelBufferIOSurfacePropertiesKey: @{}
    };
    CVPixelBufferPoolCreate(kCFAllocatorDefault, NULL, (__bridge CFDictionaryRef)attrs, &_bgraPool);
    _bgraPoolW = w;
    _bgraPoolH = h;
    return _bgraPool;
}

- (CVPixelBufferPoolRef)poolForOutputDimensions:(size_t)w height:(size_t)h format:(OSType)fmt {
    if (_outPool && _outPoolW == w && _outPoolH == h && _outPoolFmt == fmt) {
        return _outPool;
    }
    if (_outPool) {
        CVPixelBufferPoolRelease(_outPool);
        _outPool = NULL;
    }
    NSDictionary *attrs = @{
        (id)kCVPixelBufferPixelFormatTypeKey: @(fmt),
        (id)kCVPixelBufferWidthKey: @(w),
        (id)kCVPixelBufferHeightKey: @(h),
        (id)kCVPixelBufferIOSurfacePropertiesKey: @{}
    };
    CVPixelBufferPoolCreate(kCFAllocatorDefault, NULL, (__bridge CFDictionaryRef)attrs, &_outPool);
    _outPoolW = w;
    _outPoolH = h;
    _outPoolFmt = fmt;
    return _outPool;
}

- (nullable CVPixelBufferRef)copyRenderedPixelBufferMatchingWidth:(size_t)width height:(size_t)height format:(OSType)fmt CF_RETURNS_RETAINED {
    VCamConfig *cfg = nil;
    CIImage *src = [self copyRawSourceCIImageWithConfig:&cfg];
    if (!src || !cfg) return NULL;

    CIImage *finalImg = [self transformImage:src toSize:CGSizeMake((CGFloat)width, (CGFloat)height) config:cfg];

    if (fmt == kCVPixelFormatType_32BGRA) {
        os_unfair_lock_lock(&_lock);
        CVPixelBufferPoolRef pool = [self poolForBGRADimensions:width height:height];
        CVPixelBufferRef outPB = NULL;
        CVReturn poolRes = pool ? CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outPB) : kCVReturnError;
        os_unfair_lock_unlock(&_lock);
        if (poolRes != kCVReturnSuccess || !outPB) {
            return NULL;
        }
        [_ciContext render:finalImg
           toCVPixelBuffer:outPB
                    bounds:CGRectMake(0, 0, (CGFloat)width, (CGFloat)height)
                colorSpace:_srgbColorSpace];
        return outPB;
    }

    if (fmt == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ||
        fmt == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ||
        fmt != kCVPixelFormatType_32BGRA) {
        OSType targetNV12Fmt = (fmt == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
            ? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            : kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
        os_unfair_lock_lock(&_lock);
        CVPixelBufferPoolRef bgraPool = [self poolForBGRADimensions:width height:height];
        CVPixelBufferPoolRef nv12Pool = [self poolForOutputDimensions:width height:height format:targetNV12Fmt];
        CVPixelBufferRef bgraPB = NULL;
        CVPixelBufferRef nv12PB = NULL;
        CVReturn r1 = bgraPool ? CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, bgraPool, &bgraPB) : kCVReturnError;
        CVReturn r2 = (r1 == kCVReturnSuccess && nv12Pool) ? CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, nv12Pool, &nv12PB) : kCVReturnError;
        os_unfair_lock_unlock(&_lock);
        if (r1 != kCVReturnSuccess || !bgraPB || r2 != kCVReturnSuccess || !nv12PB) {
            if (bgraPB) CVPixelBufferRelease(bgraPB);
            if (nv12PB) CVPixelBufferRelease(nv12PB);
            return NULL;
        }

        [_ciContext render:finalImg
           toCVPixelBuffer:bgraPB
                    bounds:CGRectMake(0, 0, (CGFloat)width, (CGFloat)height)
                colorSpace:_srgbColorSpace];

        BOOL fullRange = (targetNV12Fmt == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange);
        VCamConvertBGRAtoNV12(bgraPB, nv12PB, fullRange);
        CVPixelBufferRelease(bgraPB);
        return nv12PB;
    }

    return NULL;
}

- (nullable CMSampleBufferRef)copyReplacedSampleBufferFromSampleBuffer:(CMSampleBufferRef)origBuffer CF_RETURNS_RETAINED {
    if (!origBuffer || !self.isEnabled) return NULL;
    if (CMGetAttachment(origBuffer, CFSTR("VCamReplaced"), NULL) != NULL) return NULL;
    CVImageBufferRef origPB = CMSampleBufferGetImageBuffer(origBuffer);
    if (!origPB) return NULL;

    size_t width = CVPixelBufferGetWidth(origPB);
    size_t height = CVPixelBufferGetHeight(origPB);
    OSType fmt = CVPixelBufferGetPixelFormatType(origPB);
    if (width == 0 || height == 0) return NULL;

    CVPixelBufferRef fakePB = [self copyRenderedPixelBufferMatchingWidth:width height:height format:fmt];
    if (!fakePB) return NULL;

    CVBufferPropagateAttachments(origPB, fakePB);

    CMVideoFormatDescriptionRef formatDesc = NULL;
    OSStatus status = CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault, fakePB, &formatDesc);
    if (status != noErr || !formatDesc) {
        CVPixelBufferRelease(fakePB);
        return NULL;
    }

    CMSampleTimingInfo timing = kCMTimingInfoInvalid;
    CMItemCount count = 0;
    CMSampleBufferGetSampleTimingInfoArray(origBuffer, 1, &timing, &count);
    if (count == 0) {
        timing.presentationTimeStamp = CMSampleBufferGetPresentationTimeStamp(origBuffer);
        timing.duration = CMSampleBufferGetDuration(origBuffer);
        timing.decodeTimeStamp = CMSampleBufferGetDecodeTimeStamp(origBuffer);
    }

    CMSampleBufferRef outSample = NULL;
    status = CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault, fakePB, formatDesc, &timing, &outSample);
    CFRelease(formatDesc);
    CVPixelBufferRelease(fakePB);

    if (status != noErr) {
        if (outSample) CFRelease(outSample);
        return NULL;
    }
    if (outSample) {
        CMSetAttachment(outSample, CFSTR("VCamReplaced"), kCFBooleanTrue, kCMAttachmentMode_ShouldNotPropagate);
        os_unfair_lock_lock(&_lock);
        _replacedFrameCount++;
        os_unfair_lock_unlock(&_lock);
    }
    return outSample;
}

- (nullable CGImageRef)copyCurrentCGImageForSize:(CGSize)targetSize CF_RETURNS_RETAINED {
    VCamConfig *cfg = nil;
    CIImage *src = [self copyRawSourceCIImageWithConfig:&cfg];
    if (!src || !cfg) return NULL;

    CGSize renderSize = targetSize;
    if (renderSize.width <= 0 || renderSize.height <= 0) {
        renderSize = src.extent.size;
    }
    if (renderSize.width <= 0 || renderSize.height <= 0) return NULL;

    if (cfg.mediaType == VCamMediaTypeImage) {
        os_unfair_lock_lock(&_lock);
        if (_cachedStaticCGImage &&
            fabs(_cachedStaticCGSize.width - renderSize.width) < 1.0 &&
            fabs(_cachedStaticCGSize.height - renderSize.height) < 1.0) {
            CGImageRef ret = CGImageRetain(_cachedStaticCGImage);
            os_unfair_lock_unlock(&_lock);
            return ret;
        }
        os_unfair_lock_unlock(&_lock);
    }

    CIImage *finalImg = [self transformImage:src toSize:renderSize config:cfg];
    CGImageRef cg = [_ciContext createCGImage:finalImg fromRect:CGRectMake(0, 0, renderSize.width, renderSize.height)];
    if (cg && cfg.mediaType == VCamMediaTypeImage) {
        os_unfair_lock_lock(&_lock);
        if (_cachedStaticCGImage) CGImageRelease(_cachedStaticCGImage);
        _cachedStaticCGImage = CGImageRetain(cg);
        _cachedStaticCGSize = renderSize;
        os_unfair_lock_unlock(&_lock);
    }
    return cg;
}

- (nullable CGImageRef)copyLatestPreviewCGImageForSize:(CGSize)targetSize CF_RETURNS_RETAINED {
    os_unfair_lock_lock(&_lock);
    BOOL needRender = (_latestPreviewCG == NULL ||
                       _previewDirty ||
                       fabs(_latestPreviewSize.width - targetSize.width) >= 2.0 ||
                       fabs(_latestPreviewSize.height - targetSize.height) >= 2.0);
    BOOL shouldLaunch = needRender && !_previewRenderInFlight;
    if (shouldLaunch) {
        _previewRenderInFlight = YES;
        _previewDirty = NO;
    }
    CGImageRef ret = _latestPreviewCG ? CGImageRetain(_latestPreviewCG) : NULL;
    os_unfair_lock_unlock(&_lock);

    if (shouldLaunch) {
        dispatch_async(_previewQueue, ^{
            CGImageRef rendered = [self copyCurrentCGImageForSize:targetSize];
            os_unfair_lock_lock(&_lock);
            if (rendered) {
                if (_latestPreviewCG) CGImageRelease(_latestPreviewCG);
                _latestPreviewCG = rendered;
                _latestPreviewSize = targetSize;
            } else {
                _previewDirty = YES;
            }
            _previewRenderInFlight = NO;
            os_unfair_lock_unlock(&_lock);
        });
    }
    return ret;
}

- (void)renderPreviewThumbnailForSize:(CGSize)size completion:(void (^)(UIImage * _Nullable image))completion {
    if (!completion) return;
    dispatch_async(_previewQueue, ^{
        CGImageRef cg = [self copyCurrentCGImageForSize:size];
        UIImage *img = nil;
        if (cg) {
            img = [UIImage imageWithCGImage:cg];
            CGImageRelease(cg);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(img);
        });
    });
}

- (nullable UIImage *)currentUIImage {
    VCamConfig *cfg = nil;
    CIImage *src = [self copyRawSourceCIImageWithConfig:&cfg];
    if (!src || !cfg) return nil;

    CGSize nat = src.extent.size;
    if (nat.width <= 0 || nat.height <= 0) return nil;
    if (cfg.rotationDegrees == 90 || cfg.rotationDegrees == 270) {
        nat = CGSizeMake(nat.height, nat.width);
    }
    CIImage *finalImg = [self transformImage:src toSize:nat config:cfg];
    CGImageRef cg = [_ciContext createCGImage:finalImg fromRect:CGRectMake(0, 0, nat.width, nat.height)];
    if (!cg) return nil;
    UIImage *ui = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return ui;
}

- (nullable NSData *)currentJPEGDataWithQuality:(CGFloat)quality {
    UIImage *img = [self currentUIImage];
    if (!img) return nil;
    return UIImageJPEGRepresentation(img, quality);
}

- (nullable CVPixelBufferRef)copyCurrentBGRAPixelBufferForWidth:(size_t)width height:(size_t)height CF_RETURNS_RETAINED {
    if (width == 0 || height == 0) {
        VCamConfig *cfg = nil;
        CIImage *src = [self copyRawSourceCIImageWithConfig:&cfg];
        if (!src) return NULL;
        width = (size_t)MAX(1.0, src.extent.size.width);
        height = (size_t)MAX(1.0, src.extent.size.height);
    }
    return [self copyRenderedPixelBufferMatchingWidth:width height:height format:kCVPixelFormatType_32BGRA];
}

@end
