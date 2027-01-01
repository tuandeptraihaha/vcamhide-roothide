#import "VCamOverlay.h"
#import "VCamShared.h"
#import "VCamEngine.h"
#import "VCamSyncServer.h"
#import "VCamDCIMPicker.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>

// ============================================================================
// Passthrough UIWindow for SpringBoard corner button
// ============================================================================

@interface VCamPassthroughWindow : UIWindow
@property (nonatomic, weak) UIView *hitTargetView;
@end

@implementation VCamPassthroughWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.rootViewController.presentedViewController) {
        return [super hitTest:point withEvent:event];
    }
    if (self.hitTargetView && !self.hitTargetView.hidden) {
        CGPoint pt = [self convertPoint:point toView:self.hitTargetView];
        if (CGRectContainsPoint(self.hitTargetView.bounds, pt)) {
            return [super hitTest:point withEvent:event];
        }
    }
    return nil;
}
@end

// ============================================================================
// Control Menu ViewController (Image, Video, Zoom +/-, Pan L/R/U/D, Rotate)
// ============================================================================

@interface VCamMenuViewController : UIViewController <PHPickerViewControllerDelegate>
@property (nonatomic, copy) void (^onConfigChanged)(void);
@property (nonatomic, copy) void (^onDismissed)(void);
@end

@implementation VCamMenuViewController {
    UISwitch *_enableSwitch;
    UISwitch *_mirrorSwitch;
    UISegmentedControl *_rotSeg;
    UISegmentedControl *_fitSeg;
    UILabel *_statusLabel;
    UILabel *_zoomLabel;
    UILabel *_offsetLabel;
    UIImageView *_previewBox;
    BOOL _pickingVideo;
    BOOL _isSpringBoard;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _isSpringBoard = [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"];
    self.view.backgroundColor = [UIColor colorWithRed:0.09 green:0.09 blue:0.11 alpha:1.0];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"VCamHide (RootHide)";
    title.font = [UIFont boldSystemFontOfSize:20];
    title.textColor = UIColor.whiteColor;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:title];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [closeBtn setTitle:@"Đóng" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:closeBtn];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:14],
        [title.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18],
        [closeBtn.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
        [closeBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18],

        [scroll.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:10],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:6],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-18],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-36]
    ]];

    _statusLabel = [[UILabel alloc] init];
    _statusLabel.font = [UIFont systemFontOfSize:13];
    _statusLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    _statusLabel.numberOfLines = 0;
    [stack addArrangedSubview:_statusLabel];

    _previewBox = [[UIImageView alloc] init];
    _previewBox.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];
    _previewBox.contentMode = UIViewContentModeScaleAspectFit;
    _previewBox.layer.cornerRadius = 10;
    _previewBox.clipsToBounds = YES;
    [_previewBox.heightAnchor constraintEqualToConstant:145].active = YES;
    [stack addArrangedSubview:_previewBox];

    _enableSwitch = [[UISwitch alloc] init];
    [_enableSwitch addTarget:self action:@selector(settingChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Bật Fake Camera" control:_enableSwitch]];

    [stack addArrangedSubview:[self actionButtonWithTitle:@"Chọn Hình Ảnh (Apply Image)" color:[UIColor systemBlueColor] action:@selector(pickImageTapped)]];
    [stack addArrangedSubview:[self actionButtonWithTitle:@"Chọn Video (Apply Video)" color:[UIColor systemIndigoColor] action:@selector(pickVideoTapped)]];

    [stack addArrangedSubview:[self actionButtonWithTitle:@"Xóa Media (Về Camera thật)" color:[UIColor systemRedColor] action:@selector(clearTapped)]];

    // Zoom +/- row
    UIView *zoomCard = [self buildZoomRow];
    [stack addArrangedSubview:zoomCard];

    // Pan Left / Right / Up / Down pad
    UIView *panCard = [self buildPanPad];
    [stack addArrangedSubview:panCard];

    _mirrorSwitch = [[UISwitch alloc] init];
    [_mirrorSwitch addTarget:self action:@selector(settingChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Lật gương (Mirror)" control:_mirrorSwitch]];

    _rotSeg = [[UISegmentedControl alloc] initWithItems:@[@"0°", @"90°", @"180°", @"270°"]];
    [_rotSeg addTarget:self action:@selector(settingChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Xoay góc" control:_rotSeg]];

    _fitSeg = [[UISegmentedControl alloc] initWithItems:@[@"Fill (Tràn)", @"Fit (Vừa)"]];
    [_fitSeg addTarget:self action:@selector(settingChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Tỉ lệ" control:_fitSeg]];

    [self refreshUI];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed && self.onDismissed) {
        self.onDismissed();
    }
}

- (UIView *)buildZoomRow {
    UIView *box = [[UIView alloc] init];
    box.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];
    box.layer.cornerRadius = 10;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = @"Thu phóng";
    lbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    lbl.textColor = UIColor.whiteColor;
    lbl.translatesAutoresizingMaskIntoConstraints = NO;

    _zoomLabel = [[UILabel alloc] init];
    _zoomLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold];
    _zoomLabel.textColor = [UIColor systemGreenColor];
    _zoomLabel.textAlignment = NSTextAlignmentCenter;
    _zoomLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *minusBtn = [self miniControlButton:@"−" color:[UIColor colorWithWhite:0.28 alpha:1.0] action:@selector(zoomOutTapped)];
    UIButton *plusBtn = [self miniControlButton:@"+" color:[UIColor systemBlueColor] action:@selector(zoomInTapped)];

    [box addSubview:lbl];
    [box addSubview:minusBtn];
    [box addSubview:_zoomLabel];
    [box addSubview:plusBtn];

    [NSLayoutConstraint activateConstraints:@[
        [box.heightAnchor constraintEqualToConstant:50],
        [lbl.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:12],
        [lbl.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],

        [plusBtn.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-10],
        [plusBtn.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
        [plusBtn.widthAnchor constraintEqualToConstant:44],
        [plusBtn.heightAnchor constraintEqualToConstant:34],

        [_zoomLabel.trailingAnchor constraintEqualToAnchor:plusBtn.leadingAnchor constant:-6],
        [_zoomLabel.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
        [_zoomLabel.widthAnchor constraintEqualToConstant:52],

        [minusBtn.trailingAnchor constraintEqualToAnchor:_zoomLabel.leadingAnchor constant:-6],
        [minusBtn.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
        [minusBtn.widthAnchor constraintEqualToConstant:44],
        [minusBtn.heightAnchor constraintEqualToConstant:34]
    ]];
    return box;
}

- (UIView *)buildPanPad {
    UIView *box = [[UIView alloc] init];
    box.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];
    box.layer.cornerRadius = 10;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = @"Di chuyển khung hình";
    lbl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    lbl.textColor = UIColor.whiteColor;
    lbl.translatesAutoresizingMaskIntoConstraints = NO;

    _offsetLabel = [[UILabel alloc] init];
    _offsetLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    _offsetLabel.textColor = [UIColor colorWithWhite:0.7 alpha:1.0];
    _offsetLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *leftBtn  = [self miniControlButton:@"◀ Trái"  color:[UIColor colorWithWhite:0.26 alpha:1.0] action:@selector(moveLeftTapped)];
    UIButton *rightBtn = [self miniControlButton:@"Phải ▶"  color:[UIColor colorWithWhite:0.26 alpha:1.0] action:@selector(moveRightTapped)];
    UIButton *upBtn    = [self miniControlButton:@"▲ Lên"   color:[UIColor colorWithWhite:0.26 alpha:1.0] action:@selector(moveUpTapped)];
    UIButton *downBtn  = [self miniControlButton:@"▼ Xuống" color:[UIColor colorWithWhite:0.26 alpha:1.0] action:@selector(moveDownTapped)];
    UIButton *resetBtn = [self miniControlButton:@"Đặt lại" color:[UIColor systemOrangeColor] action:@selector(resetTransformTapped)];

    UIStackView *padRow = [[UIStackView alloc] initWithArrangedSubviews:@[leftBtn, upBtn, downBtn, rightBtn, resetBtn]];
    padRow.axis = UILayoutConstraintAxisHorizontal;
    padRow.spacing = 6;
    padRow.distribution = UIStackViewDistributionFillEqually;
    padRow.translatesAutoresizingMaskIntoConstraints = NO;

    [box addSubview:lbl];
    [box addSubview:_offsetLabel];
    [box addSubview:padRow];

    [NSLayoutConstraint activateConstraints:@[
        [lbl.topAnchor constraintEqualToAnchor:box.topAnchor constant:10],
        [lbl.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:12],
        [_offsetLabel.centerYAnchor constraintEqualToAnchor:lbl.centerYAnchor],
        [_offsetLabel.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-12],

        [padRow.topAnchor constraintEqualToAnchor:lbl.bottomAnchor constant:8],
        [padRow.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:10],
        [padRow.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-10],
        [padRow.heightAnchor constraintEqualToConstant:36],
        [padRow.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-10]
    ]];
    return box;
}

- (UIButton *)miniControlButton:(NSString *)title color:(UIColor *)color action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    btn.titleLabel.adjustsFontSizeToFitWidth = YES;
    btn.backgroundColor = color;
    btn.layer.cornerRadius = 8;
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (UIView *)rowWithTitle:(NSString *)title control:(UIView *)ctrl {
    UIView *row = [[UIView alloc] init];
    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    lbl.textColor = UIColor.whiteColor;
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    ctrl.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:lbl];
    [row addSubview:ctrl];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:36],
        [lbl.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [lbl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [ctrl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [ctrl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [lbl.trailingAnchor constraintLessThanOrEqualToAnchor:ctrl.leadingAnchor constant:-12]
    ]];
    return row;
}

- (UIButton *)actionButtonWithTitle:(NSString *)title color:(UIColor *)color action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    btn.backgroundColor = color;
    btn.layer.cornerRadius = 10;
    [btn.heightAnchor constraintEqualToConstant:44].active = YES;
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (VCamConfig *)activeReadableConfig {
    return _isSpringBoard ? VCamLoadGlobalOnlyConfig() : VCamLoadEffectiveConfig();
}

- (void)refreshUI {
    VCamConfig *cfg = [self activeReadableConfig];
    _enableSwitch.on = cfg.enabled;
    _mirrorSwitch.on = cfg.mirrored;
    _rotSeg.selectedSegmentIndex = (cfg.rotationDegrees / 90) % 4;
    _fitSeg.selectedSegmentIndex = (cfg.fitMode == VCamFitModeAspectFit) ? 1 : 0;
    _zoomLabel.text = [NSString stringWithFormat:@"%.1fx", cfg.zoomScale];
    _offsetLabel.text = [NSString stringWithFormat:@"X: %+.2f | Y: %+.2f", cfg.offsetX, cfg.offsetY];

    NSString *typeStr = @"Chưa chọn media";
    if (cfg.mediaType == VCamMediaTypeImage) typeStr = @"Hình ảnh";
    else if (cfg.mediaType == VCamMediaTypeVideo) typeStr = @"Video (Lặp)";

    NSString *scope = _isSpringBoard ? @"Global (Màn hình chính)" : (cfg.isFromGlobal ? @"Nguồn: Global" : @"Nguồn: App hiện tại");
    if (_isSpringBoard) {
        _statusLabel.text = [NSString stringWithFormat:@"%@ | %@ | %@",
                             cfg.enabled ? @"ĐANG BẬT" : @"ĐANG TẮT",
                             typeStr,
                             scope];
    } else {
        _statusLabel.text = [NSString stringWithFormat:@"%@ | %@ | %@\nFrames: %llu | Photos: %llu",
                             cfg.enabled ? @"ĐANG BẬT" : @"ĐANG TẮT",
                             typeStr,
                             scope,
                             [[VCamEngine shared] replacedFrameCount],
                             [[VCamEngine shared] replacedPhotoCount]];
    }

    [[VCamEngine shared] reloadConfig];
    __weak __typeof__(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[VCamEngine shared] renderPreviewThumbnailForSize:CGSizeMake(400, 400) completion:^(UIImage *img) {
            __strong __typeof__(weakSelf) strongSelf = weakSelf;
            if (strongSelf) {
                strongSelf->_previewBox.image = img;
            }
        }];
    });
}

- (void)showAlert:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"VCamHide" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)saveConfig:(VCamConfig *)cfg mediaData:(NSData *)mediaData sourceVideoPath:(NSString *)srcVideo fileName:(NSString *)fileName {
    _statusLabel.text = @"Đang lưu và áp dụng...";
    cfg.updatedAt = NSDate.date.timeIntervalSince1970;
    BOOL isSB = _isSpringBoard;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL ok = NO;
        if (isSB) {
            ok = VCamSaveGlobalConfigAndMedia(cfg, mediaData, srcVideo, fileName);
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                 CFSTR("com.vcamhide.configChanged"),
                                                 NULL, NULL, true);
        } else {
            NSString *localDir = VCamLocalDirectory();
            if (mediaData || srcVideo.length > 0) {
                VCamClearMediaInDirectory(localDir);
                if (fileName.length > 0) {
                    NSString *dest = [localDir stringByAppendingPathComponent:fileName];
                    if (mediaData) {
                        if ([mediaData writeToFile:dest atomically:YES]) cfg.mediaFilePath = dest;
                    } else if (srcVideo.length > 0) {
                        [[NSFileManager defaultManager] removeItemAtPath:dest error:nil];
                        if ([[NSFileManager defaultManager] copyItemAtPath:srcVideo toPath:dest error:nil]) cfg.mediaFilePath = dest;
                    }
                }
            }
            ok = VCamSaveConfig(cfg, localDir);
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) {
                [self showAlert:@"Không thể lưu cấu hình vào bộ nhớ. Hãy thử mở trực tiếp app VCamHide."];
            }
            [self refreshUI];
            if (self.onConfigChanged) self.onConfigChanged();
        });
    });
}

- (void)settingChanged {
    VCamConfig *cfg = [self activeReadableConfig];
    if (_enableSwitch.isOn && cfg.mediaType == VCamMediaTypeNone) {
        _enableSwitch.on = NO;
        [self showAlert:@"Hãy chọn Hình ảnh hoặc Video trước khi bật Fake Camera."];
        return;
    }
    cfg.enabled = _enableSwitch.isOn;
    cfg.mirrored = _mirrorSwitch.isOn;
    cfg.rotationDegrees = _rotSeg.selectedSegmentIndex * 90;
    cfg.fitMode = (_fitSeg.selectedSegmentIndex == 1) ? VCamFitModeAspectFit : VCamFitModeAspectFill;
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)zoomInTapped {
    VCamConfig *cfg = [self activeReadableConfig];
    cfg.zoomScale = MIN(4.0, cfg.zoomScale + 0.1);
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)zoomOutTapped {
    VCamConfig *cfg = [self activeReadableConfig];
    cfg.zoomScale = MAX(0.3, cfg.zoomScale - 0.1);
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)moveLeftTapped {
    VCamConfig *cfg = [self activeReadableConfig];
    cfg.offsetX = MAX(-1.5, cfg.offsetX - 0.05);
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)moveRightTapped {
    VCamConfig *cfg = [self activeReadableConfig];
    cfg.offsetX = MIN(1.5, cfg.offsetX + 0.05);
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)moveUpTapped {
    VCamConfig *cfg = [self activeReadableConfig];
    cfg.offsetY = MIN(1.5, cfg.offsetY + 0.05);
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)moveDownTapped {
    VCamConfig *cfg = [self activeReadableConfig];
    cfg.offsetY = MAX(-1.5, cfg.offsetY - 0.05);
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)resetTransformTapped {
    VCamConfig *cfg = [self activeReadableConfig];
    cfg.zoomScale = 1.0;
    cfg.offsetX = 0.0;
    cfg.offsetY = 0.0;
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)presentSystemPickerForVideo:(BOOL)isVideo {
    _pickingVideo = isVideo;
    PHPickerConfiguration *pCfg = [[PHPickerConfiguration alloc] init];
    pCfg.selectionLimit = 1;
    pCfg.filter = isVideo ? [PHPickerFilter videosFilter] : [PHPickerFilter imagesFilter];
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:pCfg];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)applyPickedDCIMFileURL:(NSURL *)fileURL isVideo:(BOOL)isVideo {
    if (!fileURL) return;
    _statusLabel.text = @"Đang xử lý media...";
    if (!isVideo) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSData *rawData = [NSData dataWithContentsOfURL:fileURL];
            NSData *jpg = rawData ? VCamDownscaleImageDataToJPEG(rawData, 1920, 0.90) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!jpg) {
                    [self showAlert:@"Không đọc được hình ảnh đã chọn."];
                    [self refreshUI];
                    return;
                }
                VCamConfig *cfg = [self activeReadableConfig];
                cfg.enabled = YES;
                cfg.mediaType = VCamMediaTypeImage;
                [self saveConfig:cfg mediaData:jpg sourceVideoPath:nil fileName:@"active_image.jpg"];
            });
        });
    } else {
        NSString *ext = fileURL.pathExtension.length > 0 ? fileURL.pathExtension.lowercaseString : @"mp4";
        NSString *fileName = [NSString stringWithFormat:@"active_video.%@", ext];
        VCamConfig *cfg = [self activeReadableConfig];
        cfg.enabled = YES;
        cfg.mediaType = VCamMediaTypeVideo;
        [self saveConfig:cfg mediaData:nil sourceVideoPath:fileURL.path fileName:fileName];
    }
}

- (void)pickImageTapped {
    _pickingVideo = NO;
    if ([VCamDCIMPickerController isDCIMReadable]) {
        VCamDCIMPickerController *dcim = [[VCamDCIMPickerController alloc] init];
        dcim.pickingVideo = NO;
        __weak __typeof__(self) weakSelf = self;
        dcim.onSelectFileURL = ^(NSURL *url) {
            [weakSelf applyPickedDCIMFileURL:url isVideo:NO];
        };
        dcim.onFallbackSystemPicker = ^{
            [weakSelf presentSystemPickerForVideo:NO];
        };
        dcim.modalPresentationStyle = UIModalPresentationPageSheet;
        [self presentViewController:dcim animated:YES completion:nil];
        return;
    }
    [self presentSystemPickerForVideo:NO];
}

- (void)pickVideoTapped {
    _pickingVideo = YES;
    if ([VCamDCIMPickerController isDCIMReadable]) {
        VCamDCIMPickerController *dcim = [[VCamDCIMPickerController alloc] init];
        dcim.pickingVideo = YES;
        __weak __typeof__(self) weakSelf = self;
        dcim.onSelectFileURL = ^(NSURL *url) {
            [weakSelf applyPickedDCIMFileURL:url isVideo:YES];
        };
        dcim.onFallbackSystemPicker = ^{
            [weakSelf presentSystemPickerForVideo:YES];
        };
        dcim.modalPresentationStyle = UIModalPresentationPageSheet;
        [self presentViewController:dcim animated:YES completion:nil];
        return;
    }
    [self presentSystemPickerForVideo:YES];
}

- (void)openCompanionAppTapped {
    BOOL launched = NO;
    UIApplication *app = [UIApplication sharedApplication];
    SEL sbLaunchSel = NSSelectorFromString(@"launchApplicationWithIdentifier:suspended:");
    if ([app respondsToSelector:sbLaunchSel]) {
        launched = ((BOOL (*)(id, SEL, NSString *, BOOL))objc_msgSend)(app, sbLaunchSel, @"com.vcamhide.app", NO);
    }
    if (!launched) {
        Class lsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (lsCls) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(lsCls, @selector(defaultWorkspace));
            if (ws) {
                launched = ((BOOL (*)(id, SEL, NSString *))objc_msgSend)(ws, @selector(openApplicationWithBundleID:), @"com.vcamhide.app");
            }
        }
    }
    if (launched) {
        [self closeTapped];
        return;
    }

    NSURL *url = [NSURL URLWithString:@"vcamhide://"];
    [app openURL:url options:@{} completionHandler:^(BOOL success) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (success) {
                [self closeTapped];
            } else {
                [self showAlert:@"Không tự mở được app VCamHide. Hãy bấm trực tiếp icon app VCamHide trên màn hình chính để chọn ảnh/video."];
            }
        });
    }];
}

- (void)clearTapped {
    VCamConfig *cfg = [self activeReadableConfig];
    cfg.enabled = NO;
    cfg.mediaType = VCamMediaTypeNone;
    cfg.mediaFilePath = nil;
    if (!_isSpringBoard) {
        VCamClearMediaInDirectory(VCamLocalDirectory());
    }
    [self saveConfig:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *res = results.firstObject;
    if (!res) return;

    _statusLabel.text = @"Đang xử lý media...";
    NSItemProvider *provider = res.itemProvider;

    if (!_pickingVideo) {
        if ([provider canLoadObjectOfClass:[UIImage class]]) {
            [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> obj, NSError *err) {
                UIImage *uimg = (UIImage *)obj;
                NSData *raw = uimg ? UIImageJPEGRepresentation(uimg, 0.90) : nil;
                NSData *ujpg = raw ? VCamDownscaleImageDataToJPEG(raw, 1920, 0.90) : nil;
                if (ujpg) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        VCamConfig *cfg = [self activeReadableConfig];
                        cfg.enabled = YES;
                        cfg.mediaType = VCamMediaTypeImage;
                        [self saveConfig:cfg mediaData:ujpg sourceVideoPath:nil fileName:@"active_image.jpg"];
                    });
                    return;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self showAlert:[NSString stringWithFormat:@"Không nạp được ảnh: %@", err.localizedDescription ?: @"Hãy chọn qua app VCamHide."]];
                    [self refreshUI];
                });
            }];
        } else {
            [self showAlert:@"Không đọc được định dạng ảnh này. Hãy chọn qua app VCamHide."];
            [self refreshUI];
        }
    } else {
        NSString *vidType = [provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]
            ? UTTypeMovie.identifier
            : provider.registeredTypeIdentifiers.firstObject;
        if (vidType.length > 0) {
            [provider loadFileRepresentationForTypeIdentifier:vidType completionHandler:^(NSURL *url, NSError *error) {
                if (!url) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [self showAlert:[NSString stringWithFormat:@"Không nạp được video: %@", error.localizedDescription ?: @"Hãy chọn qua app VCamHide."]];
                        [self refreshUI];
                    });
                    return;
                }
                NSString *ext = url.pathExtension.length > 0 ? url.pathExtension.lowercaseString : @"mp4";
                NSString *fileName = [NSString stringWithFormat:@"active_video.%@", ext];
                VCamConfig *cfg = [self activeReadableConfig];
                cfg.enabled = YES;
                cfg.mediaType = VCamMediaTypeVideo;
                cfg.updatedAt = NSDate.date.timeIntervalSince1970;

                BOOL ok = NO;
                if (_isSpringBoard) {
                    ok = VCamSaveGlobalConfigAndMedia(cfg, nil, url.path, fileName);
                    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                         CFSTR("com.vcamhide.configChanged"),
                                                         NULL, NULL, true);
                } else {
                    NSString *localDir = VCamLocalDirectory();
                    VCamClearMediaInDirectory(localDir);
                    NSString *dest = [localDir stringByAppendingPathComponent:fileName];
                    [[NSFileManager defaultManager] removeItemAtPath:dest error:nil];
                    if ([[NSFileManager defaultManager] copyItemAtPath:url.path toPath:dest error:nil]) {
                        cfg.mediaFilePath = dest;
                    }
                    ok = VCamSaveConfig(cfg, localDir);
                }

                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!ok) {
                        [self showAlert:@"Không thể lưu video vào bộ nhớ."];
                    }
                    [self refreshUI];
                    if (self.onConfigChanged) self.onConfigChanged();
                });
            }];
        }
    }
}

@end

// ============================================================================
// Overlay Manager
// ============================================================================

@implementation VCamOverlayManager {
    UIButton *_floatingBtn;
    VCamPassthroughWindow *_sbWindow;
    __weak UIWindow *_attachedWindow;
    BOOL _isSpringBoard;
}

+ (instancetype)shared {
    static VCamOverlayManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[VCamOverlayManager alloc] init];
    });
    return inst;
}

- (UIButton *)createFloatingButtonInBounds:(CGRect)bounds {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    CGFloat x = MAX(16, bounds.size.width - 78);
    btn.frame = CGRectMake(x, 60, 64, 34);
    btn.layer.cornerRadius = 17;
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [btn setTitle:@"VCam" forState:UIControlStateNormal];
    [btn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    btn.layer.shadowColor = UIColor.blackColor.CGColor;
    btn.layer.shadowOpacity = 0.4;
    btn.layer.shadowRadius = 4;
    btn.layer.shadowOffset = CGSizeMake(0, 2);

    [btn addTarget:self action:@selector(openMenu) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [btn addGestureRecognizer:pan];
    return btn;
}

- (void)attachSpringBoardOverlayIfNeeded {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if (![bid isEqualToString:@"com.apple.springboard"]) return;
    _isSpringBoard = YES;

    dispatch_async(dispatch_get_main_queue(), ^{
        if (_sbWindow) {
            [self refreshButtonBadge];
            return;
        }

        UIWindowScene *activeScene = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) {
                activeScene = (UIWindowScene *)s;
                if (s.activationState == UISceneActivationStateForegroundActive) break;
            }
        }

        VCamPassthroughWindow *win = activeScene
            ? [[VCamPassthroughWindow alloc] initWithWindowScene:activeScene]
            : [[VCamPassthroughWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        win.windowLevel = UIWindowLevelAlert + 50;
        win.backgroundColor = UIColor.clearColor;
        win.opaque = NO;

        UIViewController *root = [[UIViewController alloc] init];
        root.view.backgroundColor = UIColor.clearColor;
        win.rootViewController = root;
        win.hidden = NO;

        if (!_floatingBtn) {
            _floatingBtn = [self createFloatingButtonInBounds:win.bounds];
        }
        [root.view addSubview:_floatingBtn];
        win.hitTargetView = _floatingBtn;

        _sbWindow = win;
        _attachedWindow = win;
        [self refreshButtonBadge];
    });
}

- (void)attachToWindowIfNeeded:(UIWindow *)window {
    if (!window) return;
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if ([bid isEqualToString:@"com.apple.springboard"]) {
        [self attachSpringBoardOverlayIfNeeded];
        return;
    }
    if ([bid isEqualToString:@"com.vcamhide.app"] ||
        [bid hasPrefix:@"com.apple.WebKit"] ||
        [window isKindOfClass:[VCamPassthroughWindow class]]) {
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (!window.rootViewController) return;

        if (!_floatingBtn) {
            _floatingBtn = [self createFloatingButtonInBounds:window.bounds];
        }

        if (_floatingBtn.superview != window) {
            [_floatingBtn removeFromSuperview];
            [window addSubview:_floatingBtn];
            _attachedWindow = window;

            BOOL hasGesture = NO;
            for (UIGestureRecognizer *gr in window.gestureRecognizers) {
                if ([gr.name isEqualToString:@"VCamToggleGesture"]) {
                    hasGesture = YES;
                    break;
                }
            }
            if (!hasGesture) {
                UITapGestureRecognizer *toggleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleButtonVisibility)];
                toggleTap.numberOfTouchesRequired = 3;
                toggleTap.numberOfTapsRequired = 2;
                toggleTap.name = @"VCamToggleGesture";
                [window addGestureRecognizer:toggleTap];
            }
        }
        [window bringSubviewToFront:_floatingBtn];
        [self refreshButtonBadge];
    });
}

- (void)refreshButtonBadge {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!_floatingBtn) return;
        BOOL on = _isSpringBoard ? VCamLoadGlobalOnlyConfig().enabled : [[VCamEngine shared] isEnabled];
        _floatingBtn.backgroundColor = on
            ? [UIColor colorWithRed:0.12 green:0.72 blue:0.35 alpha:0.92]
            : [UIColor colorWithRed:0.15 green:0.15 blue:0.18 alpha:0.84];
    });
}

- (void)toggleButtonVisibility {
    if (!_floatingBtn) return;
    _floatingBtn.hidden = !_floatingBtn.hidden;
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *parent = _floatingBtn.superview;
    if (!parent) return;
    CGPoint delta = [pan translationInView:parent];
    CGPoint center = _floatingBtn.center;
    center.x = MAX(36, MIN(parent.bounds.size.width - 36, center.x + delta.x));
    center.y = MAX(55, MIN(parent.bounds.size.height - 45, center.y + delta.y));
    _floatingBtn.center = center;
    [pan setTranslation:CGPointZero inView:parent];
}

- (void)openMenu {
    if (_isSpringBoard && _sbWindow) {
        [_sbWindow makeKeyAndVisible];
    }

    UIViewController *topVC = _attachedWindow.rootViewController;
    while (topVC.presentedViewController) {
        topVC = topVC.presentedViewController;
    }
    if (!topVC) return;

    VCamMenuViewController *menu = [[VCamMenuViewController alloc] init];
    __weak __typeof__(self) weakSelf = self;
    menu.onConfigChanged = ^{
        [weakSelf refreshButtonBadge];
    };
    menu.onDismissed = ^{
        if (_isSpringBoard && _sbWindow) {
            [_sbWindow resignKeyWindow];
        }
    };
    menu.modalPresentationStyle = UIModalPresentationPageSheet;
    [topVC presentViewController:menu animated:YES completion:nil];
}

@end
