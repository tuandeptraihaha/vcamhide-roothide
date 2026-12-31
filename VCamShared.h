#import <Foundation/Foundation.h>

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
@property (nonatomic, assign) BOOL overlayVisible;
@property (nonatomic, assign) NSTimeInterval updatedAt;
@property (nonatomic, assign) BOOL isFromGlobal;
@end

FOUNDATION_EXPORT NSString *VCamGetJBRoot(void);
FOUNDATION_EXPORT NSString *VCamGlobalDirectory(void);
FOUNDATION_EXPORT NSString *VCamLocalDirectory(void);

FOUNDATION_EXPORT VCamConfig *VCamLoadEffectiveConfig(void);
FOUNDATION_EXPORT BOOL VCamSaveConfig(VCamConfig *config, NSString *directory);
FOUNDATION_EXPORT void VCamClearMediaInDirectory(NSString *directory);

NS_ASSUME_NONNULL_END
