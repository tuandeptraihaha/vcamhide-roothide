#import "MainViewController.h"
#import "../VCamShared.h"
#import "../VCamDCIMPicker.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <math.h>

@interface MainViewController () <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@end

@implementation MainViewController {
    UISwitch *_enableSwitch;
    UISwitch *_mirrorSwitch;
    UISegmentedControl *_rotSeg;
    UISegmentedControl *_fitSeg;
    UILabel *_statusLabel;
    UILabel *_zoomLabel;
    UILabel *_offsetLabel;
    UIImageView *_previewView;
    CIContext *_ciCtx;
    BOOL _pickingVideo;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"VCamHide";
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    _ciCtx = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @NO}];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-18],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-36]
    ]];

    _statusLabel = [[UILabel alloc] init];
    _statusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _statusLabel.textColor = [UIColor secondaryLabelColor];
    _statusLabel.numberOfLines = 0;
    [stack addArrangedSubview:_statusLabel];

    _previewView = [[UIImageView alloc] init];
    _previewView.backgroundColor = [UIColor secondarySystemBackgroundColor];
    _previewView.contentMode = UIViewContentModeScaleAspectFit;
    _previewView.layer.cornerRadius = 14;
    _previewView.clipsToBounds = YES;
    [_previewView.heightAnchor constraintEqualToConstant:200].active = YES;
    [stack addArrangedSubview:_previewView];

    _enableSwitch = [[UISwitch alloc] init];
    [_enableSwitch addTarget:self action:@selector(settingsChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Bật Fake Camera (Global)" control:_enableSwitch]];

    [stack addArrangedSubview:[self buttonWithTitle:@"Chọn Hình Ảnh Áp Dụng" color:[UIColor systemBlueColor] action:@selector(pickImageTapped)]];
    [stack addArrangedSubview:[self buttonWithTitle:@"Chọn Video Áp Dụng (Lặp)" color:[UIColor systemIndigoColor] action:@selector(pickVideoTapped)]];
    [stack addArrangedSubview:[self buttonWithTitle:@"Xóa Media & Tắt Fake Camera" color:[UIColor systemRedColor] action:@selector(clearTapped)]];

    [stack addArrangedSubview:[self buildZoomRow]];
    [stack addArrangedSubview:[self buildPanPad]];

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
    note.text = @"• Nhớ bật inject cho app cần fake trong RootHide (VarClean / AppList).\n"
                @"• Nút nổi VCam cũng hiện ở góc màn hình chính để bật/tắt, zoom +/- và di chuyển nhanh.";
    [stack addArrangedSubview:note];

    [self reloadUI];
}

- (UIView *)buildZoomRow {
    UIView *box = [[UIView alloc] init];
    box.backgroundColor = [UIColor secondarySystemBackgroundColor];
    box.layer.cornerRadius = 12;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = @"Thu phóng";
    lbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;

    _zoomLabel = [[UILabel alloc] init];
    _zoomLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold];
    _zoomLabel.textColor = [UIColor systemBlueColor];
    _zoomLabel.textAlignment = NSTextAlignmentCenter;
    _zoomLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *minusBtn = [self miniButton:@"−" color:[UIColor systemGrayColor] action:@selector(zoomOutTapped)];
    UIButton *plusBtn = [self miniButton:@"+" color:[UIColor systemBlueColor] action:@selector(zoomInTapped)];

    [box addSubview:lbl];
    [box addSubview:minusBtn];
    [box addSubview:_zoomLabel];
    [box addSubview:plusBtn];

    [NSLayoutConstraint activateConstraints:@[
        [box.heightAnchor constraintEqualToConstant:52],
        [lbl.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
        [lbl.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],

        [plusBtn.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-12],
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
    box.backgroundColor = [UIColor secondarySystemBackgroundColor];
    box.layer.cornerRadius = 12;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = @"Di chuyển khung hình";
    lbl.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;

    _offsetLabel = [[UILabel alloc] init];
    _offsetLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    _offsetLabel.textColor = [UIColor secondaryLabelColor];
    _offsetLabel.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *leftBtn  = [self miniButton:@"◀ Trái"  color:[UIColor systemGrayColor] action:@selector(moveLeftTapped)];
    UIButton *upBtn    = [self miniButton:@"▲ Lên"   color:[UIColor systemGrayColor] action:@selector(moveUpTapped)];
    UIButton *downBtn  = [self miniButton:@"▼ Xuống" color:[UIColor systemGrayColor] action:@selector(moveDownTapped)];
    UIButton *rightBtn = [self miniButton:@"Phải ▶"  color:[UIColor systemGrayColor] action:@selector(moveRightTapped)];
    UIButton *resetBtn = [self miniButton:@"Đặt lại" color:[UIColor systemOrangeColor] action:@selector(resetTransformTapped)];

    UIStackView *pad = [[UIStackView alloc] initWithArrangedSubviews:@[leftBtn, upBtn, downBtn, rightBtn, resetBtn]];
    pad.axis = UILayoutConstraintAxisHorizontal;
    pad.spacing = 6;
    pad.distribution = UIStackViewDistributionFillEqually;
    pad.translatesAutoresizingMaskIntoConstraints = NO;

    [box addSubview:lbl];
    [box addSubview:_offsetLabel];
    [box addSubview:pad];

    [NSLayoutConstraint activateConstraints:@[
        [lbl.topAnchor constraintEqualToAnchor:box.topAnchor constant:10],
        [lbl.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
        [_offsetLabel.centerYAnchor constraintEqualToAnchor:lbl.centerYAnchor],
        [_offsetLabel.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-14],

        [pad.topAnchor constraintEqualToAnchor:lbl.bottomAnchor constant:8],
        [pad.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:12],
        [pad.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-12],
        [pad.heightAnchor constraintEqualToConstant:36],
        [pad.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-10]
    ]];
    return box;
}

- (UIButton *)miniButton:(NSString *)title color:(UIColor *)color action:(SEL)sel {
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

- (UIImage *)renderPreviewImage:(UIImage *)rawImg config:(VCamConfig *)cfg {
    if (!rawImg || !rawImg.CGImage) return rawImg;
    CGImagePropertyOrientation cgOrient = kCGImagePropertyOrientationUp;
    switch (rawImg.imageOrientation) {
        case UIImageOrientationDown: cgOrient = kCGImagePropertyOrientationDown; break;
        case UIImageOrientationLeft: cgOrient = kCGImagePropertyOrientationLeft; break;
        case UIImageOrientationRight: cgOrient = kCGImagePropertyOrientationRight; break;
        case UIImageOrientationUpMirrored: cgOrient = kCGImagePropertyOrientationUpMirrored; break;
        case UIImageOrientationDownMirrored: cgOrient = kCGImagePropertyOrientationDownMirrored; break;
        case UIImageOrientationLeftMirrored: cgOrient = kCGImagePropertyOrientationLeftMirrored; break;
        case UIImageOrientationRightMirrored: cgOrient = kCGImagePropertyOrientationRightMirrored; break;
        default: break;
    }
    CIImage *img = [[CIImage imageWithCGImage:rawImg.CGImage] imageByApplyingCGOrientation:cgOrient];
    CGRect ext0 = img.extent;
    if (ext0.size.width <= 0 || ext0.size.height <= 0) return rawImg;
    img = [img imageByApplyingTransform:CGAffineTransformMakeTranslation(-ext0.origin.x, -ext0.origin.y)];

    NSInteger deg = ((cfg.rotationDegrees % 360) + 360) % 360;
    if (deg != 0) {
        CGFloat rad = -(CGFloat)deg * M_PI / 180.0;
        img = [img imageByApplyingTransform:CGAffineTransformMakeRotation(rad)];
        CGRect ext = img.extent;
        img = [img imageByApplyingTransform:CGAffineTransformMakeTranslation(-ext.origin.x, -ext.origin.y)];
    }
    if (cfg.mirrored) {
        CGRect ext = img.extent;
        CGAffineTransform flip = CGAffineTransformTranslate(CGAffineTransformMakeScale(-1.0, 1.0), -ext.size.width, 0);
        img = [img imageByApplyingTransform:flip];
        CGRect newExt = img.extent;
        img = [img imageByApplyingTransform:CGAffineTransformMakeTranslation(-newExt.origin.x, -newExt.origin.y)];
    }

    CGSize targetSize = CGSizeMake(600, 600);
    CGRect srcExt = img.extent;
    CGFloat sx = targetSize.width / srcExt.size.width;
    CGFloat sy = targetSize.height / srcExt.size.height;
    CGFloat baseScale = (cfg.fitMode == VCamFitModeAspectFit) ? MIN(sx, sy) : MAX(sx, sy);
    CGFloat scale = baseScale * cfg.zoomScale;
    CGFloat scaledW = srcExt.size.width * scale;
    CGFloat scaledH = srcExt.size.height * scale;
    CGFloat tx = (targetSize.width - scaledW) * 0.5 + cfg.offsetX * (targetSize.width * 0.5);
    CGFloat ty = (targetSize.height - scaledH) * 0.5 + cfg.offsetY * (targetSize.height * 0.5);

    img = [img imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CGRect post = img.extent;
    img = [img imageByApplyingTransform:CGAffineTransformMakeTranslation(tx - post.origin.x, ty - post.origin.y)];
    CIImage *bg = [[CIImage imageWithColor:[CIColor blackColor]] imageByCroppingToRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
    CIImage *out = [[img imageByCompositingOverImage:bg] imageByCroppingToRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
    CGImageRef cg = [_ciCtx createCGImage:out fromRect:CGRectMake(0, 0, targetSize.width, targetSize.height)];
    if (!cg) return rawImg;
    UIImage *res = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return res;
}

- (void)reloadUI {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    _enableSwitch.on = cfg.enabled;
    _mirrorSwitch.on = cfg.mirrored;
    _rotSeg.selectedSegmentIndex = (cfg.rotationDegrees / 90) % 4;
    _fitSeg.selectedSegmentIndex = (cfg.fitMode == VCamFitModeAspectFit) ? 1 : 0;
    _zoomLabel.text = [NSString stringWithFormat:@"%.1fx", cfg.zoomScale];
    _offsetLabel.text = [NSString stringWithFormat:@"X: %+.2f | Y: %+.2f", cfg.offsetX, cfg.offsetY];

    NSString *mediaText = @"Chưa có media";
    if (cfg.mediaType == VCamMediaTypeImage && cfg.mediaFilePath.length > 0) {
        mediaText = @"Hình ảnh đã nạp";
    } else if (cfg.mediaType == VCamMediaTypeVideo && cfg.mediaFilePath.length > 0) {
        mediaText = @"Video đã nạp (tự động lặp)";
    } else {
        _previewView.image = nil;
    }

    _statusLabel.text = [NSString stringWithFormat:@"Trạng thái: %@ • %@\nJBRoot: %@",
                         cfg.enabled ? @"ĐANG BẬT" : @"ĐANG TẮT",
                         mediaText,
                         VCamGetJBRoot().length > 0 ? VCamGetJBRoot() : @"(Rootless/Default)"];

    if (cfg.mediaType != VCamMediaTypeNone && cfg.mediaFilePath.length > 0) {
        NSTimeInterval expectedTs = cfg.updatedAt;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            UIImage *rendered = nil;
            if (cfg.mediaType == VCamMediaTypeImage) {
                UIImage *raw = [UIImage imageWithContentsOfFile:cfg.mediaFilePath];
                rendered = [self renderPreviewImage:raw config:cfg];
            } else if (cfg.mediaType == VCamMediaTypeVideo) {
                AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:cfg.mediaFilePath] options:nil];
                AVAssetImageGenerator *gen = [[AVAssetImageGenerator alloc] initWithAsset:asset];
                gen.appliesPreferredTrackTransform = YES;
                gen.maximumSize = CGSizeMake(600, 600);
                CGImageRef cg = [gen copyCGImageAtTime:kCMTimeZero actualTime:NULL error:nil];
                if (cg) {
                    UIImage *raw = [UIImage imageWithCGImage:cg];
                    CGImageRelease(cg);
                    rendered = [self renderPreviewImage:raw config:cfg];
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                if (VCamLoadGlobalOnlyConfig().updatedAt == expectedTs) {
                    _previewView.image = rendered;
                }
            });
        });
    }
}

- (void)showAlert:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"VCamHide" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)saveAndNotify:(VCamConfig *)cfg mediaData:(NSData *)mediaData sourceVideoPath:(NSString *)srcVideo fileName:(NSString *)fileName {
    _statusLabel.text = @"Đang lưu và áp dụng...";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        BOOL ok = VCamSaveGlobalConfigAndMedia(cfg, mediaData, srcVideo, fileName);
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.vcamhide.configChanged"),
                                             NULL, NULL, true);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) {
                [self showAlert:@"Không ghi được cấu hình Global (kiểm tra quyền ghi RootHide)."];
            }
            [self reloadUI];
        });
    });
}

- (void)settingsChanged {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    if (_enableSwitch.isOn && cfg.mediaType == VCamMediaTypeNone) {
        _enableSwitch.on = NO;
        [self showAlert:@"Vui lòng chọn Hình Ảnh hoặc Video trước khi bật Fake Camera."];
        return;
    }
    cfg.enabled = _enableSwitch.isOn;
    cfg.mirrored = _mirrorSwitch.isOn;
    cfg.rotationDegrees = _rotSeg.selectedSegmentIndex * 90;
    cfg.fitMode = (_fitSeg.selectedSegmentIndex == 1) ? VCamFitModeAspectFit : VCamFitModeAspectFill;
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)zoomInTapped {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    cfg.zoomScale = MIN(4.0, cfg.zoomScale + 0.1);
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)zoomOutTapped {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    cfg.zoomScale = MAX(0.3, cfg.zoomScale - 0.1);
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)moveLeftTapped {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    cfg.offsetX = MAX(-1.5, cfg.offsetX - 0.05);
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)moveRightTapped {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    cfg.offsetX = MIN(1.5, cfg.offsetX + 0.05);
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)moveUpTapped {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    cfg.offsetY = MIN(1.5, cfg.offsetY + 0.05);
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)moveDownTapped {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    cfg.offsetY = MAX(-1.5, cfg.offsetY - 0.05);
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)resetTransformTapped {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    cfg.zoomScale = 1.0;
    cfg.offsetX = 0.0;
    cfg.offsetY = 0.0;
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)presentSystemImagePickerForVideo:(BOOL)isVideo {
    _pickingVideo = isVideo;
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.mediaTypes = @[isVideo ? UTTypeMovie.identifier : UTTypeImage.identifier];
    if (isVideo) {
        picker.videoQuality = UIImagePickerControllerQualityTypeHigh;
        picker.videoExportPreset = AVAssetExportPresetPassthrough;
    }
    picker.allowsEditing = NO;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)applyPickedDCIMFileURL:(NSURL *)fileURL isVideo:(BOOL)isVideo {
    if (!fileURL) return;
    _statusLabel.text = @"Đang nạp ảnh/video...";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
        BOOL ok = NO;
        if (!isVideo) {
            NSData *rawData = [NSData dataWithContentsOfURL:fileURL];
            NSData *jpg = rawData ? VCamDownscaleImageDataToJPEG(rawData, 1920, 0.90) : nil;
            if (jpg) {
                cfg.enabled = YES;
                cfg.mediaType = VCamMediaTypeImage;
                ok = VCamSaveGlobalConfigAndMedia(cfg, jpg, nil, @"active_image.jpg");
            }
        } else {
            NSString *ext = fileURL.pathExtension.length > 0 ? fileURL.pathExtension.lowercaseString : @"mp4";
            NSString *fileName = [NSString stringWithFormat:@"active_video.%@", ext];
            cfg.enabled = YES;
            cfg.mediaType = VCamMediaTypeVideo;
            ok = VCamSaveGlobalConfigAndMedia(cfg, nil, fileURL.path, fileName);
        }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.vcamhide.configChanged"),
                                             NULL, NULL, true);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) [self showAlert:@"Không lưu được media đã chọn."];
            [self reloadUI];
        });
    });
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
            [weakSelf presentSystemImagePickerForVideo:NO];
        };
        dcim.modalPresentationStyle = UIModalPresentationPageSheet;
        [self presentViewController:dcim animated:YES completion:nil];
        return;
    }
    [self presentSystemImagePickerForVideo:NO];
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
            [weakSelf presentSystemImagePickerForVideo:YES];
        };
        dcim.modalPresentationStyle = UIModalPresentationPageSheet;
        [self presentViewController:dcim animated:YES completion:nil];
        return;
    }
    [self presentSystemImagePickerForVideo:YES];
}

- (void)clearTapped {
    VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
    cfg.enabled = NO;
    cfg.mediaType = VCamMediaTypeNone;
    cfg.mediaFilePath = nil;
    [self saveAndNotify:cfg mediaData:nil sourceVideoPath:nil fileName:nil];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info {
    [picker dismissViewControllerAnimated:YES completion:nil];
    _statusLabel.text = @"Đang nạp ảnh/video...";

    NSURL *imageURL = info[UIImagePickerControllerImageURL];
    UIImage *origImage = info[UIImagePickerControllerOriginalImage];
    NSURL *videoURL = info[UIImagePickerControllerMediaURL];

    if (!_pickingVideo && (imageURL || origImage)) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSData *rawData = imageURL ? [NSData dataWithContentsOfURL:imageURL] : nil;
            NSData *jpg = rawData ? VCamDownscaleImageDataToJPEG(rawData, 1920, 0.90) : nil;
            if (!jpg && origImage) {
                NSData *origData = UIImageJPEGRepresentation(origImage, 0.90);
                jpg = origData ? VCamDownscaleImageDataToJPEG(origData, 1920, 0.90) : origData;
            }
            if (!jpg) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self showAlert:@"Không đọc được dữ liệu hình ảnh đã chọn."];
                    [self reloadUI];
                });
                return;
            }
            VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
            cfg.enabled = YES;
            cfg.mediaType = VCamMediaTypeImage;
            BOOL ok = VCamSaveGlobalConfigAndMedia(cfg, jpg, nil, @"active_image.jpg");
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                 CFSTR("com.vcamhide.configChanged"),
                                                 NULL, NULL, true);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!ok) [self showAlert:@"Lưu hình ảnh thất bại (kiểm tra quyền ghi)."];
                [self reloadUI];
            });
        });
    } else if (videoURL) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *ext = videoURL.pathExtension.length > 0 ? videoURL.pathExtension.lowercaseString : @"mp4";
            NSString *fileName = [NSString stringWithFormat:@"active_video.%@", ext];
            VCamConfig *cfg = VCamLoadGlobalOnlyConfig();
            cfg.enabled = YES;
            cfg.mediaType = VCamMediaTypeVideo;
            BOOL ok = VCamSaveGlobalConfigAndMedia(cfg, nil, videoURL.path, fileName);
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                 CFSTR("com.vcamhide.configChanged"),
                                                 NULL, NULL, true);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!ok) [self showAlert:@"Lưu video thất bại (kiểm tra quyền ghi)."];
                [self reloadUI];
            });
        });
    } else {
        [self showAlert:@"Không lấy được file từ thư viện ảnh."];
        [self reloadUI];
    }
}

@end
