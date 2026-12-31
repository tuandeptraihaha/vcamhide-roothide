#import "VCamShared.h"
#import <dlfcn.h>
#import <sys/stat.h>

@implementation VCamConfig
- (instancetype)init {
    self = [super init];
    if (self) {
        _enabled = NO;
        _mediaType = VCamMediaTypeNone;
        _rotationDegrees = 0;
        _mirrored = NO;
        _fitMode = VCamFitModeAspectFill;
        _overlayVisible = YES;
        _updatedAt = 0;
    }
    return self;
}
@end

static void VCamEnsureDirectory(NSString *dir) {
    if (dir.length == 0) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:dir]) {
        [fm createDirectoryAtPath:dir
      withIntermediateDirectories:YES
                       attributes:@{NSFilePosixPermissions: @(0755)}
                            error:nil];
    }
    chmod(dir.UTF8String, 0755);
}

NSString *VCamGetJBRoot(void) {
    static NSString *cachedJBRoot = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Dl_info info;
        if (dladdr((const void *)&VCamGetJBRoot, &info) && info.dli_fname) {
            NSString *path = [NSString stringWithUTF8String:info.dli_fname];
            NSRange jbRange = [path rangeOfString:@".jbroot-"];
            if (jbRange.location != NSNotFound) {
                NSRange slashRange = [path rangeOfString:@"/"
                                                 options:0
                                                   range:NSMakeRange(jbRange.location, path.length - jbRange.location)];
                if (slashRange.location != NSNotFound) {
                    cachedJBRoot = [path substringToIndex:slashRange.location];
                    return;
                }
            }
            if ([path hasPrefix:@"/var/jb/"] || [path hasPrefix:@"/private/var/jb/"]) {
                cachedJBRoot = @"/var/jb";
                return;
            }
        }
        // Fallback probe for companion app or non-dylib contexts
        NSString *appPath = NSBundle.mainBundle.bundlePath;
        NSRange jbRange = [appPath rangeOfString:@".jbroot-"];
        if (jbRange.location != NSNotFound) {
            NSRange slashRange = [appPath rangeOfString:@"/"
                                                options:0
                                                  range:NSMakeRange(jbRange.location, appPath.length - jbRange.location)];
            if (slashRange.location != NSNotFound) {
                cachedJBRoot = [appPath substringToIndex:slashRange.location];
                return;
            }
        }
        if ([[NSFileManager defaultManager] fileExistsAtPath:@"/var/jb"]) {
            cachedJBRoot = @"/var/jb";
            return;
        }
        cachedJBRoot = @"";
    });
    return cachedJBRoot;
}

NSString *VCamGlobalDirectory(void) {
    NSString *jbroot = VCamGetJBRoot();
    NSString *dir = nil;
    if (jbroot.length > 0) {
        dir = [jbroot stringByAppendingPathComponent:@"Library/Application Support/VCamHide"];
    } else {
        dir = @"/var/mobile/Library/Application Support/VCamHide";
    }
    VCamEnsureDirectory(dir);
    return dir;
}

NSString *VCamLocalDirectory(void) {
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    if (caches.length == 0) {
        caches = NSTemporaryDirectory();
    }
    NSString *dir = [caches stringByAppendingPathComponent:@"VCamHide"];
    VCamEnsureDirectory(dir);
    return dir;
}

static VCamConfig *VCamReadConfigFromDirectory(NSString *dir, BOOL isGlobal) {
    if (dir.length == 0) return nil;
    NSString *plistPath = [dir stringByAppendingPathComponent:@"config.plist"];
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;

    VCamConfig *cfg = [[VCamConfig alloc] init];
    cfg.enabled = [dict[@"enabled"] boolValue];
    cfg.mediaType = (VCamMediaType)[dict[@"mediaType"] integerValue];
    NSString *relName = dict[@"mediaFileName"];
    if ([relName isKindOfClass:[NSString class]] && relName.length > 0) {
        NSString *full = [dir stringByAppendingPathComponent:relName];
        if ([[NSFileManager defaultManager] fileExistsAtPath:full]) {
            cfg.mediaFilePath = full;
        } else {
            cfg.mediaType = VCamMediaTypeNone;
        }
    }
    cfg.rotationDegrees = [dict[@"rotationDegrees"] integerValue];
    cfg.mirrored = [dict[@"mirrored"] boolValue];
    cfg.fitMode = (VCamFitMode)[dict[@"fitMode"] integerValue];
    if (dict[@"overlayVisible"] != nil) {
        cfg.overlayVisible = [dict[@"overlayVisible"] boolValue];
    }
    cfg.updatedAt = [dict[@"updatedAt"] doubleValue];
    cfg.isFromGlobal = isGlobal;
    return cfg;
}

VCamConfig *VCamLoadEffectiveConfig(void) {
    VCamConfig *localCfg = VCamReadConfigFromDirectory(VCamLocalDirectory(), NO);
    VCamConfig *globalCfg = VCamReadConfigFromDirectory(VCamGlobalDirectory(), YES);

    if (localCfg && globalCfg) {
        return (globalCfg.updatedAt > localCfg.updatedAt) ? globalCfg : localCfg;
    }
    if (localCfg) return localCfg;
    if (globalCfg) return globalCfg;
    return [[VCamConfig alloc] init];
}

BOOL VCamSaveConfig(VCamConfig *config, NSString *directory) {
    if (!config || directory.length == 0) return NO;
    VCamEnsureDirectory(directory);

    NSString *fileName = @"";
    if (config.mediaFilePath.length > 0) {
        fileName = config.mediaFilePath.lastPathComponent;
        chmod(config.mediaFilePath.UTF8String, 0644);
    }

    NSDictionary *dict = @{
        @"enabled": @(config.enabled),
        @"mediaType": @(config.mediaType),
        @"mediaFileName": fileName ?: @"",
        @"rotationDegrees": @(config.rotationDegrees),
        @"mirrored": @(config.mirrored),
        @"fitMode": @(config.fitMode),
        @"overlayVisible": @(config.overlayVisible),
        @"updatedAt": @(NSDate.date.timeIntervalSince1970)
    };

    NSString *plistPath = [directory stringByAppendingPathComponent:@"config.plist"];
    BOOL ok = [dict writeToFile:plistPath atomically:YES];
    if (ok) {
        chmod(plistPath.UTF8String, 0644);
    }
    return ok;
}

void VCamClearMediaInDirectory(NSString *directory) {
    if (directory.length == 0) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *names = @[@"active_image.jpg", @"active_image.png", @"active_video.mp4", @"active_video.mov"];
    for (NSString *name in names) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:path]) {
            [fm removeItemAtPath:path error:nil];
        }
    }
}
