#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface VCamDCIMPickerController : UIViewController

@property (nonatomic, assign) BOOL pickingVideo;
@property (nonatomic, copy, nullable) void (^onSelectFileURL)(NSURL *fileURL);
@property (nonatomic, copy, nullable) void (^onFallbackSystemPicker)(void);

+ (BOOL)isDCIMReadable;

@end

NS_ASSUME_NONNULL_END
