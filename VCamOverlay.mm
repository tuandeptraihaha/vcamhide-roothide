#import "VCamOverlay.h"
#import "VCamShared.h"
#import "VCamEngine.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface VCamMenuViewController : UIViewController <PHPickerViewControllerDelegate>
@property (nonatomic, copy) void (^onConfigChanged)(void);
@end

@implementation VCamMenuViewController {
    UISwitch *_enableSwitch;
    UISwitch *_mirrorSwitch;
    UISegmentedControl *_rotSeg;
    UISegmentedControl *_fitSeg;
    UILabel *_statusLabel;
    UIImageView *_previewBox;
    BOOL _pickingVideo;
}

- (void)viewDidLoad {
    [super viewDidLoad];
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

    _statusLabel = [[UILabel alloc] init];
    _statusLabel.font = [UIFont systemFontOfSize:13];
    _statusLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    _statusLabel.numberOfLines = 2;
    _statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_statusLabel];

    _previewBox = [[UIImageView alloc] init];
    _previewBox.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];
    _previewBox.contentMode = UIViewContentModeScaleAspectFit;
    _previewBox.layer.cornerRadius = 10;
    _previewBox.clipsToBounds = YES;
    _previewBox.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_previewBox];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    // Enable row
    _enableSwitch = [[UISwitch alloc] init];
    [_enableSwitch addTarget:self action:@selector(settingChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Bật Fake Camera" control:_enableSwitch]];

    // Media picker buttons
    UIButton *imgBtn = [self actionButtonWithTitle:@"Chọn Hình Ảnh (Apply Image)" color:[UIColor systemBlueColor] action:@selector(pickImageTapped)];
    UIButton *vidBtn = [self actionButtonWithTitle:@"Chọn Video (Apply Video)" color:[UIColor systemIndigoColor] action:@selector(pickVideoTapped)];
    UIButton *clearBtn = [self actionButtonWithTitle:@"Xóa Media (Về Camera thật)" color:[UIColor systemRedColor] action:@selector(clearTapped)];
    [stack addArrangedSubview:imgBtn];
    [stack addArrangedSubview:vidBtn];
    [stack addArrangedSubview:clearBtn];

    // Mirror row
    _mirrorSwitch = [[UISwitch alloc] init];
    [_mirrorSwitch addTarget:self action:@selector(settingChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Lật gương (Mirror)" control:_mirrorSwitch]];

    // Rotation
    _rotSeg = [[UISegmentedControl alloc] initWithItems:@[@"0°", @"90°", @"180°", @"270°"]];
    [_rotSeg addTarget:self action:@selector(settingChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Xoay khung hình" control:_rotSeg]];

    // Fit mode
    _fitSeg = [[UISegmentedControl alloc] initWithItems:@[@"Fill (Tràn)", @"Fit (Vừa)"]];
    [_fitSeg addTarget:self action:@selector(settingChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Tỉ lệ" control:_fitSeg]];

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"Mẹo: Chạm đúp 3 ngón tay vào màn hình để ẩn/hiện nút nổi VCam.";
    hint.font = [UIFont systemFontOfSize:12];
    hint.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    hint.numberOfLines = 0;
    [stack addArrangedSubview:hint];

    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [title.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [closeBtn.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
        [closeBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],

        [_statusLabel.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:8],
        [_statusLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [_statusLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],

        [_previewBox.topAnchor constraintEqualToAnchor:_statusLabel.bottomAnchor constant:12],
        [_previewBox.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [_previewBox.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
        [_previewBox.heightAnchor constraintEqualToConstant:150],

        [stack.topAnchor constraintEqualToAnchor:_previewBox.bottomAnchor constant:16],
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20]
    ]];

    [self refreshUI];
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

- (void)refreshUI {
    VCamConfig *cfg = VCamLoadEffectiveConfig();
    _enableSwitch.on = cfg.enabled;
    _mirrorSwitch.on = cfg.mirrored;
    _rotSeg.selectedSegmentIndex = (cfg.rotationDegrees / 90) % 4;
    _fitSeg.selectedSegmentIndex = (cfg.fitMode == VCamFitModeAspectFit) ? 1 : 0;

    NSString *typeStr = @"Chưa chọn media";
    if (cfg.mediaType == VCamMediaTypeImage) typeStr = @"Đang nạp: Hình ảnh";
    else if (cfg.mediaType == VCamMediaTypeVideo) typeStr = @"Đang nạp: Video (Lặp)";

    NSString *sourceStr = cfg.isFromGlobal ? @"Nguồn: App Global" : @"Nguồn: App hiện tại";
    _statusLabel.text = [NSString stringWithFormat:@"%@ | %@ | %@",
                         cfg.enabled ? @"ĐANG BẬT" : @"ĐANG TẮT",
                         typeStr,
                         sourceStr];

    UIImage *thumb = [[VCamEngine shared] currentUIImage];
    _previewBox.image = thumb;
}

- (void)saveCurrentSettingsWithConfig:(VCamConfig *)cfg {
    VCamSaveConfig(cfg, VCamLocalDirectory());
    [[VCamEngine shared] reloadConfig];
    [self refreshUI];
    if (self.onConfigChanged) self.onConfigChanged();
}

- (void)settingChanged {
    VCamConfig *cfg = VCamLoadEffectiveConfig();
    cfg.enabled = _enableSwitch.isOn;
    cfg.mirrored = _mirrorSwitch.isOn;
    cfg.rotationDegrees = _rotSeg.selectedSegmentIndex * 90;
    cfg.fitMode = (_fitSeg.selectedSegmentIndex == 1) ? VCamFitModeAspectFit : VCamFitModeAspectFill;
    [self saveCurrentSettingsWithConfig:cfg];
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
    VCamClearMediaInDirectory(VCamLocalDirectory());
    VCamConfig *cfg = VCamLoadEffectiveConfig();
    cfg.enabled = NO;
    cfg.mediaType = VCamMediaTypeNone;
    cfg.mediaFilePath = nil;
    [self saveCurrentSettingsWithConfig:cfg];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *res = results.firstObject;
    if (!res) return;

    NSItemProvider *provider = res.itemProvider;
    NSString *localDir = VCamLocalDirectory();

    if (!_pickingVideo && [provider canLoadObjectOfClass:[UIImage class]]) {
        [provider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
            UIImage *img = (UIImage *)object;
            if (!img) return;
            NSData *jpg = UIImageJPEGRepresentation(img, 0.95);
            if (!jpg) return;
            VCamClearMediaInDirectory(localDir);
            NSString *dest = [localDir stringByAppendingPathComponent:@"active_image.jpg"];
            [jpg writeToFile:dest atomically:YES];
            dispatch_async(dispatch_get_main_queue(), ^{
                VCamConfig *cfg = VCamLoadEffectiveConfig();
                cfg.enabled = YES;
                cfg.mediaType = VCamMediaTypeImage;
                cfg.mediaFilePath = dest;
                [self saveCurrentSettingsWithConfig:cfg];
            });
        }];
    } else if (_pickingVideo && [provider hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
        [provider loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
            if (!url) return;
            VCamClearMediaInDirectory(localDir);
            NSString *dest = [localDir stringByAppendingPathComponent:@"active_video.mp4"];
            NSURL *destURL = [NSURL fileURLWithPath:dest];
            [[NSFileManager defaultManager] removeItemAtURL:destURL error:nil];
            NSError *cpErr = nil;
            [[NSFileManager defaultManager] copyItemAtURL:url toURL:destURL error:&cpErr];
            if (cpErr) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                VCamConfig *cfg = VCamLoadEffectiveConfig();
                cfg.enabled = YES;
                cfg.mediaType = VCamMediaTypeVideo;
                cfg.mediaFilePath = dest;
                [self saveCurrentSettingsWithConfig:cfg];
            });
        }];
    }
}

@end

@implementation VCamOverlayManager {
    UIButton *_floatingBtn;
    __weak UIWindow *_attachedWindow;
}

+ (instancetype)shared {
    static VCamOverlayManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[VCamOverlayManager alloc] init];
    });
    return inst;
}

- (void)attachToWindowIfNeeded:(UIWindow *)window {
    if (!window) return;
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if ([bid isEqualToString:@"com.apple.springboard"] ||
        [bid isEqualToString:@"com.vcamhide.app"] ||
        [bid hasPrefix:@"com.apple.WebKit"]) {
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (!_floatingBtn) {
            _floatingBtn = [UIButton buttonWithType:UIButtonTypeCustom];
            _floatingBtn.frame = CGRectMake(16, 120, 62, 34);
            _floatingBtn.layer.cornerRadius = 17;
            _floatingBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
            [_floatingBtn setTitle:@"VCam" forState:UIControlStateNormal];
            [_floatingBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            _floatingBtn.layer.shadowColor = UIColor.blackColor.CGColor;
            _floatingBtn.layer.shadowOpacity = 0.35;
            _floatingBtn.layer.shadowRadius = 4;
            _floatingBtn.layer.shadowOffset = CGSizeMake(0, 2);

            [_floatingBtn addTarget:self action:@selector(openMenu) forControlEvents:UIControlEventTouchUpInside];
            UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
            [_floatingBtn addGestureRecognizer:pan];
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
    if (!_floatingBtn) return;
    BOOL on = [[VCamEngine shared] isEnabled];
    _floatingBtn.backgroundColor = on
        ? [UIColor colorWithRed:0.12 green:0.72 blue:0.35 alpha:0.92]
        : [UIColor colorWithRed:0.15 green:0.15 blue:0.18 alpha:0.82];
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
    center.x = MAX(35, MIN(parent.bounds.size.width - 35, center.x + delta.x));
    center.y = MAX(55, MIN(parent.bounds.size.height - 45, center.y + delta.y));
    _floatingBtn.center = center;
    [pan setTranslation:CGPointZero inView:parent];
}

- (void)openMenu {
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
    menu.modalPresentationStyle = UIModalPresentationPageSheet;
    [topVC presentViewController:menu animated:YES completion:nil];
}

@end
