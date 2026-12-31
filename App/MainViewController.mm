#import "MainViewController.h"
#import "../VCamShared.h"
#import <AVFoundation/AVFoundation.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface MainViewController () <PHPickerViewControllerDelegate>
@end

@implementation MainViewController {
    UISwitch *_enableSwitch;
    UISwitch *_mirrorSwitch;
    UISegmentedControl *_rotSeg;
    UISegmentedControl *_fitSeg;
    UILabel *_statusLabel;
    UIImageView *_previewView;
    BOOL _pickingVideo;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"VCamHide";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:16],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-20],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-40]
    ]];

    _statusLabel = [[UILabel alloc] init];
    _statusLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    _statusLabel.textColor = [UIColor secondaryLabelColor];
    _statusLabel.numberOfLines = 0;
    [stack addArrangedSubview:_statusLabel];

    _previewView = [[UIImageView alloc] init];
    _previewView.backgroundColor = [UIColor secondarySystemBackgroundColor];
    _previewView.contentMode = UIViewContentModeScaleAspectFit;
    _previewView.layer.cornerRadius = 14;
    _previewView.clipsToBounds = YES;
    [_previewView.heightAnchor constraintEqualToConstant:210].active = YES;
    [stack addArrangedSubview:_previewView];

    _enableSwitch = [[UISwitch alloc] init];
    [_enableSwitch addTarget:self action:@selector(settingsChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Bật Fake Camera (Global)" control:_enableSwitch]];

    [stack addArrangedSubview:[self buttonWithTitle:@"Chọn Hình Ảnh Áp Dụng" color:[UIColor systemBlueColor] action:@selector(pickImageTapped)]];
    [stack addArrangedSubview:[self buttonWithTitle:@"Chọn Video Áp Dụng (Lặp)" color:[UIColor systemIndigoColor] action:@selector(pickVideoTapped)]];
    [stack addArrangedSubview:[self buttonWithTitle:@"Xóa Media & Tắt Fake Camera" color:[UIColor systemRedColor] action:@selector(clearTapped)]];

    _mirrorSwitch = [[UISwitch alloc] init];
    [_mirrorSwitch addTarget:self action:@selector(settingsChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Lật gương (Mirror)" control:_mirrorSwitch]];

    _rotSeg = [[UISegmentedControl alloc] initWithItems:@[@"0°", @"90°", @"180°", @"270°"]];
    [_rotSeg addTarget:self action:@selector(settingsChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Xoay góc" control:_rotSeg]];

    _fitSeg = [[UISegmentedControl alloc] initWithItems:@[@"Fill (Tràn)", @"Fit (Vừa)"]];
    [_fitSeg addTarget:self action:@selector(settingsChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Tỉ lệ" control:_fitSeg]];

    UILabel *note = [[UILabel alloc] init];
    note.numberOfLines = 0;
    note.font = [UIFont systemFontOfSize:13];
    note.textColor = [UIColor secondaryLabelColor];
    note.text = @"• Bật App mục tiêu trong RootHide (VarClean / AppList) để inject tweak.\n"
                @"• Trong app đang mở camera, bạn cũng có thể bấm nút nổi VCam (hoặc chạm đúp 3 ngón) để chọn ảnh/video trực tiếp.";
    [stack addArrangedSubview:note];

    [self reloadUI];
}

- (UIView *)rowWithTitle:(NSString *)title control:(UIView *)ctrl {
    UIView *row = [[UIView alloc] init];
    row.backgroundColor = [UIColor secondarySystemBackgroundColor];
    row.layer.cornerRadius = 12;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    ctrl.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:lbl];
    [row addSubview:ctrl];

    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:52],
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [ctrl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14],
        [ctrl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [lbl.trailingAnchor constraintLessThanOrEqualToAnchor:ctrl.leadingAnchor constant:-10]
    ]];
    return row;
}

- (UIButton *)buttonWithTitle:(NSString *)title color:(UIColor *)color action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    btn.backgroundColor = color;
    btn.layer.cornerRadius = 12;
    [btn.heightAnchor constraintEqualToConstant:48].active = YES;
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (VCamConfig *)loadGlobalConfig {
    NSString *dir = VCamGlobalDirectory();
    NSString *plistPath = [dir stringByAppendingPathComponent:@"config.plist"];
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    VCamConfig *cfg = [[VCamConfig alloc] init];
    if ([dict isKindOfClass:[NSDictionary class]]) {
        cfg.enabled = [dict[@"enabled"] boolValue];
        cfg.mediaType = (VCamMediaType)[dict[@"mediaType"] integerValue];
        NSString *rel = dict[@"mediaFileName"];
        if ([rel isKindOfClass:[NSString class]] && rel.length > 0) {
            NSString *full = [dir stringByAppendingPathComponent:rel];
            if ([[NSFileManager defaultManager] fileExistsAtPath:full]) {
                cfg.mediaFilePath = full;
            } else {
                cfg.mediaType = VCamMediaTypeNone;
            }
        }
        cfg.rotationDegrees = [dict[@"rotationDegrees"] integerValue];
        cfg.mirrored = [dict[@"mirrored"] boolValue];
        cfg.fitMode = (VCamFitMode)[dict[@"fitMode"] integerValue];
    }
    return cfg;
}

- (void)reloadUI {
    VCamConfig *cfg = [self loadGlobalConfig];
    _enableSwitch.on = cfg.enabled;
    _mirrorSwitch.on = cfg.mirrored;
    _rotSeg.selectedSegmentIndex = (cfg.rotationDegrees / 90) % 4;
    _fitSeg.selectedSegmentIndex = (cfg.fitMode == VCamFitModeAspectFit) ? 1 : 0;

    NSString *mediaText = @"Chưa có media";
    _previewView.image = nil;

    if (cfg.mediaType == VCamMediaTypeImage && cfg.mediaFilePath.length > 0) {
        mediaText = @"Hình ảnh đã nạp";
        _previewView.image = [UIImage imageWithContentsOfFile:cfg.mediaFilePath];
    } else if (cfg.mediaType == VCamMediaTypeVideo && cfg.mediaFilePath.length > 0) {
        mediaText = @"Video đã nạp (tự động lặp)";
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:cfg.mediaFilePath] options:nil];
        AVAssetImageGenerator *gen = [[AVAssetImageGenerator alloc] initWithAsset:asset];
        gen.appliesPreferredTrackTransform = YES;
        CGImageRef cg = [gen copyCGImageAtTime:kCMTimeZero actualTime:NULL error:nil];
        if (cg) {
            _previewView.image = [UIImage imageWithCGImage:cg];
            CGImageRelease(cg);
        }
    }

    _statusLabel.text = [NSString stringWithFormat:@"Trạng thái: %@ • %@\nJBRoot: %@",
                         cfg.enabled ? @"ĐANG BẬT" : @"ĐANG TẮT",
                         mediaText,
                         VCamGetJBRoot().length > 0 ? VCamGetJBRoot() : @"(Rootless/Default)"];
}

- (void)saveAndNotify:(VCamConfig *)cfg {
    VCamSaveConfig(cfg, VCamGlobalDirectory());
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.vcamhide.configChanged"),
                                         NULL,
                                         NULL,
                                         true);
    [self reloadUI];
}

- (void)settingsChanged {
    VCamConfig *cfg = [self loadGlobalConfig];
    cfg.enabled = _enableSwitch.isOn;
    cfg.mirrored = _mirrorSwitch.isOn;
    cfg.rotationDegrees = _rotSeg.selectedSegmentIndex * 90;
    cfg.fitMode = (_fitSeg.selectedSegmentIndex == 1) ? VCamFitModeAspectFit : VCamFitModeAspectFill;
    [self saveAndNotify:cfg];
}

- (void)pickImageTapped {
    _pickingVideo = NO;
    PHPickerConfiguration *pCfg = [[PHPickerConfiguration alloc] init];
    pCfg.selectionLimit = 1;
    pCfg.filter = [PHPickerFilter imagesFilter];
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:pCfg];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)pickVideoTapped {
    _pickingVideo = YES;
    PHPickerConfiguration *pCfg = [[PHPickerConfiguration alloc] init];
    pCfg.selectionLimit = 1;
    pCfg.filter = [PHPickerFilter videosFilter];
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:pCfg];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)clearTapped {
    VCamClearMediaInDirectory(VCamGlobalDirectory());
    VCamConfig *cfg = [self loadGlobalConfig];
    cfg.enabled = NO;
    cfg.mediaType = VCamMediaTypeNone;
    cfg.mediaFilePath = nil;
    [self saveAndNotify:cfg];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *res = results.firstObject;
    if (!res) return;

    NSItemProvider *provider = res.itemProvider;
    NSString *globalDir = VCamGlobalDirectory();

    if (!_pickingVideo && [provider canLoadObjectOfClass:[UIImage class]]) {
        [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
            UIImage *img = (UIImage *)object;
            if (!img) return;
            NSData *jpg = UIImageJPEGRepresentation(img, 0.95);
            if (!jpg) return;
            VCamClearMediaInDirectory(globalDir);
            NSString *dest = [globalDir stringByAppendingPathComponent:@"active_image.jpg"];
            [jpg writeToFile:dest atomically:YES];
            dispatch_async(dispatch_get_main_queue(), ^{
                VCamConfig *cfg = [self loadGlobalConfig];
                cfg.enabled = YES;
                cfg.mediaType = VCamMediaTypeImage;
                cfg.mediaFilePath = dest;
                [self saveAndNotify:cfg];
            });
        }];
    } else if (_pickingVideo && [provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
        [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
            if (!url) return;
            VCamClearMediaInDirectory(globalDir);
            NSString *dest = [globalDir stringByAppendingPathComponent:@"active_video.mp4"];
            NSURL *destURL = [NSURL fileURLWithPath:dest];
            [[NSFileManager defaultManager] removeItemAtURL:destURL error:nil];
            NSError *cpErr = nil;
            [[NSFileManager defaultManager] copyItemAtURL:url toURL:destURL error:&cpErr];
            if (cpErr) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                VCamConfig *cfg = [self loadGlobalConfig];
                cfg.enabled = YES;
                cfg.mediaType = VCamMediaTypeVideo;
                cfg.mediaFilePath = dest;
                [self saveAndNotify:cfg];
            });
        }];
    }
}

@end
