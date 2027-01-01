#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <CoreImage/CoreImage.h>
#import <UIKit/UIKit.h>
#import "VCamShared.h"

NS_ASSUME_NONNULL_BEGIN

@interface VCamEngine : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) BOOL isEnabled;
@property (nonatomic, readonly) VCamConfig *activeConfig;
@property (nonatomic, readonly) uint64_t replacedFrameCount;
@property (nonatomic, readonly) uint64_t replacedPhotoCount;

- (void)incrementPhotoCount;

- (void)reloadConfig;
- (void)syncAndReloadAsync;
- (nullable CMSampleBufferRef)copyReplacedSampleBufferFromSampleBuffer:(CMSampleBufferRef)origBuffer CF_RETURNS_RETAINED;
- (nullable CGImageRef)copyCurrentCGImageForSize:(CGSize)targetSize CF_RETURNS_RETAINED;
- (nullable CGImageRef)copyLatestPreviewCGImageForSize:(CGSize)targetSize CF_RETURNS_RETAINED;
- (void)renderPreviewThumbnailForSize:(CGSize)size completion:(void (^)(UIImage * _Nullable image))completion;
- (nullable UIImage *)currentUIImage;
- (nullable NSData *)currentJPEGDataWithQuality:(CGFloat)quality;
- (nullable CVPixelBufferRef)copyCurrentBGRAPixelBufferForWidth:(size_t)width height:(size_t)height CF_RETURNS_RETAINED;

@end

NS_ASSUME_NONNULL_END
