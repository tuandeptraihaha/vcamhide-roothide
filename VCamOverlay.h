#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface VCamOverlayManager : NSObject

+ (instancetype)shared;
- (void)attachSpringBoardOverlayIfNeeded;
- (void)attachToWindowIfNeeded:(UIWindow *)window;
- (void)refreshButtonBadge;

@end

NS_ASSUME_NONNULL_END
