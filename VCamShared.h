#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, VCamMediaType) {
    VCamMediaTypeNone = 0,
    VCamMediaTypeImage = 1,
    VCamMediaTypeVideo = 2
};

typedef NS_ENUM(NSInteger, VCamFitMode) {
    VCamFitModeAspectFill = 0,
    VCamFitModeAspectFit = 1
};

@interface VCamConfig : NSObject
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) VCamMediaType mediaType;
@property (nonatomic, copy, nullable) NSString *mediaFilePath;
@property (nonatomic, assign) NSInteger rotationDegrees; // 0, 90, 180, 270
@property (nonatomic, assign) BOOL mirrored;
@property (nonatomic, assign) VCamFitMode fitMode;
@property (nonatomic, assign) CGFloat zoomScale; // 0.3 .. 3.0, default 1.0
@property (nonatomic, assign) CGFloat offsetX;   // -1.5 .. 1.5, default 0.0
@property (nonatomic, assign) CGFloat offsetY;   // -1.5 .. 1.5, default 0.0
@property (nonatomic, assign) BOOL overlayVisible;
@property (nonatomic, assign) NSTimeInterval updatedAt;
@property (nonatomic, assign) BOOL isFromGlobal;
@end

FOUNDATION_EXPORT NSString *VCamGetJBRoot(void);
FOUNDATION_EXPORT NSString *VCamGlobalDirectory(void);
FOUNDATION_EXPORT NSString *VCamFallbackGlobalDirectory(void);
FOUNDATION_EXPORT NSString *VCamLocalDirectory(void);

FOUNDATION_EXPORT VCamConfig *VCamLoadEffectiveConfig(void);
FOUNDATION_EXPORT VCamConfig *VCamLoadGlobalOnlyConfig(void);
FOUNDATION_EXPORT BOOL VCamSaveConfig(VCamConfig *config, NSString *directory);
FOUNDATION_EXPORT BOOL VCamSaveGlobalConfigAndMedia(VCamConfig *config, NSData * _Nullable mediaData, NSString * _Nullable sourceVideoPath, NSString * _Nullable fileName);
FOUNDATION_EXPORT void VCamClearMediaInDirectory(NSString *directory);
FOUNDATION_EXPORT NSData * _Nullable VCamDownscaleImageDataToJPEG(NSData *rawData, NSUInteger maxPixelSize, CGFloat quality);

NS_ASSUME_NONNULL_END
