#import "VCamSyncServer.h"
#import "VCamShared.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <unistd.h>
#import <signal.h>
#import <string.h>

static const uint16_t kVCamSyncPort = 48921;

static void VCamWriteAll(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = send(fd, p + sent, len - sent, 0);
        if (n <= 0) break;
        sent += (size_t)n;
    }
}

static void VCamHandleClient(int clientFd) {
    @autoreleasepool {
        char reqBuf[2048];
        ssize_t n = recv(clientFd, reqBuf, sizeof(reqBuf) - 1, 0);
        if (n <= 0) {
            close(clientFd);
            return;
        }
        reqBuf[n] = '\0';

        if (strncmp(reqBuf, "GET /ping", 9) == 0) {
            const char *resp = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok";
            VCamWriteAll(clientFd, resp, strlen(resp));
        } else if (strncmp(reqBuf, "GET /config", 11) == 0) {
            VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
            NSString *fileName = cfg.mediaFilePath ? cfg.mediaFilePath.lastPathComponent : @"";
            NSDictionary *dict = @{
                @"enabled": @(cfg.enabled),
                @"mediaType": @(cfg.mediaType),
                @"mediaFileName": fileName ?: @"",
                @"rotationDegrees": @(cfg.rotationDegrees),
                @"mirrored": @(cfg.mirrored),
                @"fitMode": @(cfg.fitMode),
                @"zoomScale": @(cfg.zoomScale),
                @"offsetX": @(cfg.offsetX),
                @"offsetY": @(cfg.offsetY),
                @"updatedAt": @(cfg.updatedAt)
            };
            NSData *plistData = [NSPropertyListSerialization dataWithPropertyList:dict
                                                                           format:NSPropertyListBinaryFormat_v1_0
                                                                          options:0
                                                                            error:nil];
            if (plistData) {
                NSString *hdr = [NSString stringWithFormat:
                                 @"HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
                                 (unsigned long)plistData.length];
                NSData *hdrData = [hdr dataUsingEncoding:NSUTF8StringEncoding];
                VCamWriteAll(clientFd, hdrData.bytes, hdrData.length);
                VCamWriteAll(clientFd, plistData.bytes, plistData.length);
            } else {
                const char *resp = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                VCamWriteAll(clientFd, resp, strlen(resp));
            }
        } else if (strncmp(reqBuf, "GET /media", 10) == 0) {
            VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
            if (cfg.mediaFilePath.length > 0 && [[NSFileManager defaultManager] fileExistsAtPath:cfg.mediaFilePath]) {
                NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:cfg.mediaFilePath error:nil];
                unsigned long long fileSize = [attrs fileSize];
                NSString *hdr = [NSString stringWithFormat:
                                 @"HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: %llu\r\nConnection: close\r\n\r\n",
                                 fileSize];
                NSData *hdrData = [hdr dataUsingEncoding:NSUTF8StringEncoding];
                VCamWriteAll(clientFd, hdrData.bytes, hdrData.length);

                FILE *fp = fopen(cfg.mediaFilePath.UTF8String, "rb");
                if (fp) {
                    uint8_t chunk[65536];
                    size_t r = 0;
                    while ((r = fread(chunk, 1, sizeof(chunk), fp)) > 0) {
                        VCamWriteAll(clientFd, chunk, r);
                    }
                    fclose(fp);
                }
            } else {
                const char *resp = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                VCamWriteAll(clientFd, resp, strlen(resp));
            }
        } else {
            const char *resp = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            VCamWriteAll(clientFd, resp, strlen(resp));
        }

        close(clientFd);
    }
}

void VCamStartSyncServerIfSpringBoard(void) {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if (![bid isEqualToString:@"com.apple.springboard"]) return;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        signal(SIGPIPE, SIG_IGN);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            int srv = socket(AF_INET, SOCK_STREAM, 0);
            if (srv < 0) return;

            int yes = 1;
            setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));

            struct sockaddr_in addr;
            memset(&addr, 0, sizeof(addr));
            addr.sin_family = AF_INET;
            addr.sin_port = htons(kVCamSyncPort);
            addr.sin_addr.s_addr = inet_addr("127.0.0.1");

            if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(srv, 16) != 0) {
                close(srv);
                return;
            }

            while (1) {
                int client = accept(srv, NULL, NULL);
                if (client >= 0) {
                    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                        VCamHandleClient(client);
                    });
                }
            }
        });
    });
}

static NSData *VCamHTTPGetBody(const char *path) {
    signal(SIGPIPE, SIG_IGN);
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return nil;

    struct timeval tv;
    tv.tv_sec = 2;
    tv.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(kVCamSyncPort);
    addr.sin_addr.s_addr = inet_addr("127.0.0.1");

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(fd);
        return nil;
    }

    char req[256];
    snprintf(req, sizeof(req), "GET %s HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n", path);
    VCamWriteAll(fd, req, strlen(req));

    NSMutableData *raw = [NSMutableData data];
    uint8_t buf[65536];
    ssize_t r = 0;
    while ((r = recv(fd, buf, sizeof(buf), 0)) > 0) {
        [raw appendBytes:buf length:(NSUInteger)r];
    }
    close(fd);

    NSData *sep = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding];
    NSRange sepRange = [raw rangeOfData:sep options:0 range:NSMakeRange(0, raw.length)];
    if (sepRange.location == NSNotFound) return nil;

    NSString *header = [[NSString alloc] initWithData:[raw subdataWithRange:NSMakeRange(0, sepRange.location)]
                                             encoding:NSUTF8StringEncoding];
    if (![header containsString:@"200 OK"]) return nil;

    NSUInteger bodyStart = NSMaxRange(sepRange);
    return [raw subdataWithRange:NSMakeRange(bodyStart, raw.length - bodyStart)];
}

BOOL VCamIsSyncServerRunning(void) {
    NSData *d = VCamHTTPGetBody("/ping");
    return d.length == 2;
}

BOOL VCamSyncFromServerToLocalIfNewer(void) {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if ([bid isEqualToString:@"com.apple.springboard"] || [bid isEqualToString:@"com.vcamhide.app"]) {
        return NO;
    }

    NSData *cfgData = VCamHTTPGetBody("/config");
    if (cfgData.length == 0) return NO;

    NSDictionary *dict = [NSPropertyListSerialization propertyListWithData:cfgData
                                                                 options:NSPropertyListImmutable
                                                                  format:NULL
                                                                   error:nil];
    if (![dict isKindOfClass:[NSDictionary class]]) return NO;

    NSTimeInterval serverUpdated = [dict[@"updatedAt"] doubleValue];
    if (serverUpdated <= 0) return NO;

    VCamConfig *localCfg = VCamLoadEffectiveConfig();
    if (localCfg.updatedAt >= serverUpdated) {
        return NO;
    }

    NSString *localDir = VCamLocalDirectory();
    VCamMediaType mType = (VCamMediaType)[dict[@"mediaType"] integerValue];
    NSString *fileName = dict[@"mediaFileName"];
    NSString *destPath = nil;

    if (mType != VCamMediaTypeNone && [fileName isKindOfClass:[NSString class]] && fileName.length > 0) {
        NSData *mediaData = VCamHTTPGetBody("/media");
        if (mediaData.length > 0) {
            VCamClearMediaInDirectory(localDir);
            destPath = [localDir stringByAppendingPathComponent:fileName];
            [mediaData writeToFile:destPath atomically:YES];
        } else {
            mType = VCamMediaTypeNone;
        }
    } else {
        VCamClearMediaInDirectory(localDir);
    }

    VCamConfig *newCfg = [[VCamConfig alloc] init];
    newCfg.enabled = [dict[@"enabled"] boolValue];
    newCfg.mediaType = mType;
    newCfg.mediaFilePath = destPath;
    newCfg.rotationDegrees = [dict[@"rotationDegrees"] integerValue];
    newCfg.mirrored = [dict[@"mirrored"] boolValue];
    newCfg.fitMode = (VCamFitMode)[dict[@"fitMode"] integerValue];
    newCfg.zoomScale = dict[@"zoomScale"] ? [dict[@"zoomScale"] doubleValue] : 1.0;
    newCfg.offsetX = dict[@"offsetX"] ? [dict[@"offsetX"] doubleValue] : 0.0;
    newCfg.offsetY = dict[@"offsetY"] ? [dict[@"offsetY"] doubleValue] : 0.0;
    newCfg.updatedAt = serverUpdated;
    return VCamSaveConfig(newCfg, localDir);
}
