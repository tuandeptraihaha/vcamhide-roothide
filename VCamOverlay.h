#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface VCamOverlayManager : NSObject

+ (instancetype)shared;
- (void)attachToWindowIfNeeded:(UIWindow *)window;

@end

NS_ASSUME_NONNULL_END
