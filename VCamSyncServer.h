#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT void VCamStartSyncServerIfSpringBoard(void);
FOUNDATION_EXPORT BOOL VCamIsSyncServerRunning(void);
FOUNDATION_EXPORT BOOL VCamSyncFromServerToLocalIfNewer(void);

NS_ASSUME_NONNULL_END
