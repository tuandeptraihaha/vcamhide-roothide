#import "VCamShared.h"
#import <ImageIO/ImageIO.h>
#import <UIKit/UIKit.h>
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
        _zoomScale = 1.0;
        _offsetX = 0.0;
        _offsetY = 0.0;
        _overlayVisible = YES;
        _updatedAt = 0;
    }
    return self;
}
@end

static BOOL VCamEnsureDirectory(NSString *dir) {
    if (dir.length == 0) return NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:dir]) {
        NSError *err = nil;
        if (![fm createDirectoryAtPath:dir
           withIntermediateDirectories:YES
                            attributes:@{NSFilePosixPermissions: @(0755)}
                                 error:&err]) {
            return NO;
        }
    }
    chmod(dir.UTF8String, 0755);
    return YES;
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
    NSString *dir = (jbroot.length > 0)
        ? [jbroot stringByAppendingPathComponent:@"usr/lib/TweakInject/VCamHideData"]
        : @"/var/mobile/Library/Application Support/VCamHide";
    VCamEnsureDirectory(dir);
    return dir;
}

NSString *VCamFallbackGlobalDirectory(void) {
    NSString *dir = @"/var/mobile/Library/Application Support/VCamHide";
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
    cfg.zoomScale = dict[@"zoomScale"] ? [dict[@"zoomScale"] doubleValue] : 1.0;
    if (cfg.zoomScale < 0.2 || cfg.zoomScale > 5.0) cfg.zoomScale = 1.0;
    cfg.offsetX = dict[@"offsetX"] ? [dict[@"offsetX"] doubleValue] : 0.0;
    cfg.offsetY = dict[@"offsetY"] ? [dict[@"offsetY"] doubleValue] : 0.0;
    if (dict[@"overlayVisible"] != nil) {
        cfg.overlayVisible = [dict[@"overlayVisible"] boolValue];
    }
    cfg.updatedAt = [dict[@"updatedAt"] doubleValue];
    cfg.isFromGlobal = isGlobal;
    return cfg;
}

VCamConfig *VCamLoadGlobalOnlyConfig(void) {
    VCamConfig *g1 = VCamReadConfigFromDirectory(VCamGlobalDirectory(), YES);
    VCamConfig *g2 = VCamReadConfigFromDirectory(VCamFallbackGlobalDirectory(), YES);
    if (g1 && g2) return (g2.updatedAt > g1.updatedAt) ? g2 : g1;
    if (g1) return g1;
    if (g2) return g2;
    VCamConfig *empty = [[VCamConfig alloc] init];
    empty.isFromGlobal = YES;
    return empty;
}

VCamConfig *VCamLoadEffectiveConfig(void) {
    VCamConfig *localCfg = VCamReadConfigFromDirectory(VCamLocalDirectory(), NO);
    VCamConfig *globalCfg = VCamLoadGlobalOnlyConfig();

    if (localCfg && globalCfg && globalCfg.updatedAt > 0) {
        return (globalCfg.updatedAt > localCfg.updatedAt) ? globalCfg : localCfg;
    }
    if (localCfg && (localCfg.updatedAt > 0 || localCfg.mediaType != VCamMediaTypeNone)) return localCfg;
    if (globalCfg && globalCfg.updatedAt > 0) return globalCfg;
    return localCfg ?: (globalCfg ?: [[VCamConfig alloc] init]);
}

BOOL VCamSaveConfig(VCamConfig *config, NSString *directory) {
    if (!config || directory.length == 0) return NO;
    if (!VCamEnsureDirectory(directory)) return NO;

    NSString *fileName = @"";
    if (config.mediaFilePath.length > 0) {
        fileName = config.mediaFilePath.lastPathComponent;
        chmod(config.mediaFilePath.UTF8String, 0644);
    }

    NSTimeInterval ts = config.updatedAt > 0 ? config.updatedAt : NSDate.date.timeIntervalSince1970;
    config.updatedAt = ts;

    NSDictionary *dict = @{
        @"enabled": @(config.enabled),
        @"mediaType": @(config.mediaType),
        @"mediaFileName": fileName ?: @"",
        @"rotationDegrees": @(config.rotationDegrees),
        @"mirrored": @(config.mirrored),
        @"fitMode": @(config.fitMode),
        @"zoomScale": @(config.zoomScale),
        @"offsetX": @(config.offsetX),
        @"offsetY": @(config.offsetY),
        @"overlayVisible": @(config.overlayVisible),
        @"updatedAt": @(ts)
    };

    NSString *plistPath = [directory stringByAppendingPathComponent:@"config.plist"];
    BOOL ok = [dict writeToFile:plistPath atomically:YES];
    if (ok) {
        chmod(plistPath.UTF8String, 0644);
    }
    return ok;
}

BOOL VCamSaveGlobalConfigAndMedia(VCamConfig *config, NSData *mediaData, NSString *sourceVideoPath, NSString *fileName) {
    NSArray<NSString *> *dirs = @[VCamGlobalDirectory(), VCamFallbackGlobalDirectory()];
    BOOL anySuccess = NO;
    config.updatedAt = NSDate.date.timeIntervalSince1970;

    for (NSString *dir in dirs) {
        if (!VCamEnsureDirectory(dir)) continue;

        if (mediaData || sourceVideoPath.length > 0) {
            VCamClearMediaInDirectory(dir);
            if (fileName.length > 0) {
                NSString *dest = [dir stringByAppendingPathComponent:fileName];
                if (mediaData) {
                    if ([mediaData writeToFile:dest atomically:YES]) {
                        chmod(dest.UTF8String, 0644);
                        config.mediaFilePath = dest;
                    }
                } else if (sourceVideoPath.length > 0) {
                    [[NSFileManager defaultManager] removeItemAtPath:dest error:nil];
                    if ([[NSFileManager defaultManager] copyItemAtPath:sourceVideoPath toPath:dest error:nil]) {
                        chmod(dest.UTF8String, 0644);
                        config.mediaFilePath = dest;
                    }
                }
            }
        } else if (config.mediaType == VCamMediaTypeNone) {
            VCamClearMediaInDirectory(dir);
            config.mediaFilePath = nil;
        } else if (config.mediaFilePath.length > 0) {
            NSString *existingName = config.mediaFilePath.lastPathComponent;
            NSString *dest = [dir stringByAppendingPathComponent:existingName];
            if (![dest isEqualToString:config.mediaFilePath] && ![[NSFileManager defaultManager] fileExistsAtPath:dest]) {
                [[NSFileManager defaultManager] copyItemAtPath:config.mediaFilePath toPath:dest error:nil];
                chmod(dest.UTF8String, 0644);
            }
            if ([[NSFileManager defaultManager] fileExistsAtPath:dest]) {
                config.mediaFilePath = dest;
            }
        }

        if (VCamSaveConfig(config, dir)) {
            anySuccess = YES;
        }
    }
    return anySuccess;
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

NSData *VCamDownscaleImageDataToJPEG(NSData *rawData, NSUInteger maxPixelSize, CGFloat quality) {
    if (rawData.length == 0) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)rawData, NULL);
    if (!src) return nil;

    NSDictionary *opts = @{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (id)kCGImageSourceShouldCacheImmediately: @YES,
        (id)kCGImageSourceThumbnailMaxPixelSize: @(maxPixelSize > 0 ? maxPixelSize : 1920)
    };
    CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
    CFRelease(src);
    if (!thumb) return nil;

    UIImage *img = [UIImage imageWithCGImage:thumb];
    CGImageRelease(thumb);
    if (!img) return nil;
    return UIImageJPEGRepresentation(img, quality);
}
