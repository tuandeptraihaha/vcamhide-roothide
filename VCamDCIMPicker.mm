#import "VCamDCIMPicker.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>

@interface VCamThumbCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, copy) NSString *representedPath;
@end

@implementation VCamThumbCell
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.contentView.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];
        self.contentView.layer.cornerRadius = 6;
        self.contentView.clipsToBounds = YES;

        _imageView = [[UIImageView alloc] initWithFrame:self.contentView.bounds];
        _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.clipsToBounds = YES;
        [self.contentView addSubview:_imageView];

        _badgeLabel = [[UILabel alloc] init];
        _badgeLabel.font = [UIFont boldSystemFontOfSize:10];
        _badgeLabel.textColor = UIColor.whiteColor;
        _badgeLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
        _badgeLabel.layer.cornerRadius = 4;
        _badgeLabel.clipsToBounds = YES;
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.hidden = YES;
        _badgeLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_badgeLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_badgeLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-4],
            [_badgeLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],
            [_badgeLabel.widthAnchor constraintGreaterThanOrEqualToConstant:36],
            [_badgeLabel.heightAnchor constraintEqualToConstant:16]
        ]];
    }
    return self;
}
@end

@interface VCamDCIMPickerController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@end

@implementation VCamDCIMPickerController {
    UICollectionView *_collectionView;
    UILabel *_emptyLabel;
    NSArray<NSURL *> *_mediaURLs;
    NSCache<NSString *, UIImage *> *_thumbCache;
    NSOperationQueue *_thumbQueue;
}

+ (BOOL)isDCIMReadable {
    NSError *err = nil;
    NSArray<NSString *> *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"/var/mobile/Media/DCIM" error:&err];
    return (!err && items.count > 0);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.08 green:0.08 blue:0.10 alpha:1.0];

    _thumbCache = [[NSCache alloc] init];
    _thumbCache.countLimit = 150;
    _thumbQueue = [[NSOperationQueue alloc] init];
    _thumbQueue.maxConcurrentOperationCount = 4;

    UIView *header = [[UIView alloc] init];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:header];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [closeBtn setTitle:@"Đóng" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.text = self.pickingVideo ? @"Chọn Video" : @"Chọn Hình Ảnh";
    titleLbl.font = [UIFont boldSystemFontOfSize:17];
    titleLbl.textColor = UIColor.whiteColor;
    titleLbl.textAlignment = NSTextAlignmentCenter;
    titleLbl.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *sysBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [sysBtn setTitle:@"Thư viện" forState:UIControlStateNormal];
    sysBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    sysBtn.hidden = (self.onFallbackSystemPicker == nil);
    [sysBtn addTarget:self action:@selector(systemPickerTapped) forControlEvents:UIControlEventTouchUpInside];
    sysBtn.translatesAutoresizingMaskIntoConstraints = NO;

    [header addSubview:closeBtn];
    [header addSubview:titleLbl];
    [header addSubview:sysBtn];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 4;
    layout.minimumLineSpacing = 4;
    layout.sectionInset = UIEdgeInsetsMake(6, 6, 16, 6);

    _collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _collectionView.backgroundColor = UIColor.clearColor;
    _collectionView.dataSource = self;
    _collectionView.delegate = self;
    [_collectionView registerClass:[VCamThumbCell class] forCellWithReuseIdentifier:@"Cell"];
    _collectionView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_collectionView];

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.text = @"Đang tải danh sách media...";
    _emptyLabel.textColor = [UIColor colorWithWhite:0.7 alpha:1.0];
    _emptyLabel.font = [UIFont systemFontOfSize:14];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_emptyLabel];

    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [header.heightAnchor constraintEqualToConstant:48],

        [closeBtn.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [closeBtn.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [titleLbl.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
        [titleLbl.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [sysBtn.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [sysBtn.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],

        [_collectionView.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [_collectionView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_collectionView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_collectionView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [_emptyLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_emptyLabel.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [_emptyLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [_emptyLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24]
    ]];

    [self scanDCIMAsync];
}

- (void)dealloc {
    [_thumbQueue cancelAllOperations];
}

- (void)scanDCIMAsync {
    BOOL wantVideo = self.pickingVideo;
    NSSet<NSString *> *exts = wantVideo
        ? [NSSet setWithArray:@[@"mov", @"mp4", @"m4v"]]
        : [NSSet setWithArray:@[@"jpg", @"jpeg", @"png", @"heic", @"webp"]];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSURL *dcimURL = [NSURL fileURLWithPath:@"/var/mobile/Media/DCIM"];
        NSDirectoryEnumerator *en = [fm enumeratorAtURL:dcimURL
                             includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLContentModificationDateKey]
                                                options:NSDirectoryEnumerationSkipsHiddenFiles
                                           errorHandler:nil];

        NSMutableArray<NSDictionary *> *found = [NSMutableArray array];
        for (NSURL *u in en) {
            NSNumber *isFile = nil;
            [u getResourceValue:&isFile forKey:NSURLIsRegularFileKey error:nil];
            if (![isFile boolValue]) continue;
            NSString *ext = u.pathExtension.lowercaseString ?: @"";
            if (![exts containsObject:ext]) continue;

            NSDate *date = nil;
            [u getResourceValue:&date forKey:NSURLContentModificationDateKey error:nil];
            [found addObject:@{@"url": u, @"date": date ?: [NSDate distantPast]}];
        }

        [found sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [b[@"date"] compare:a[@"date"]];
        }];

        NSMutableArray<NSURL *> *urls = [NSMutableArray arrayWithCapacity:found.count];
        for (NSDictionary *d in found) {
            [urls addObject:d[@"url"]];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            _mediaURLs = urls;
            _emptyLabel.hidden = (urls.count > 0);
            if (urls.count == 0) {
                _emptyLabel.text = wantVideo
                    ? @"Không tìm thấy video trong DCIM.\nHãy bấm nút 'Thư viện' ở góc trên phải."
                    : @"Không tìm thấy ảnh trong DCIM.\nHãy bấm nút 'Thư viện' ở góc trên phải.";
            }
            [_collectionView reloadData];
        });
    });
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)systemPickerTapped {
    void (^cb)(void) = self.onFallbackSystemPicker;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb();
    }];
}

#pragma mark - UICollectionView

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return _mediaURLs.count;
}

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat w = floor((collectionView.bounds.size.width - 20.0) / 3.0);
    w = MAX(60.0, w);
    return CGSizeMake(w, w);
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    VCamThumbCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"Cell" forIndexPath:indexPath];
    NSURL *url = _mediaURLs[indexPath.item];
    NSString *path = url.path;
    cell.representedPath = path;
    cell.badgeLabel.hidden = !self.pickingVideo;
    if (self.pickingVideo) {
        cell.badgeLabel.text = @" VIDEO ";
    }

    UIImage *cached = [_thumbCache objectForKey:path];
    if (cached) {
        cell.imageView.image = cached;
        return cell;
    }

    cell.imageView.image = nil;
    BOOL isVid = self.pickingVideo;
    __weak VCamThumbCell *weakCell = cell;
    [_thumbQueue addOperationWithBlock:^{
        UIImage *thumb = nil;
        if (!isVid) {
            CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
            if (src) {
                NSDictionary *opts = @{
                    (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                    (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                    (id)kCGImageSourceThumbnailMaxPixelSize: @(240)
                };
                CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
                CFRelease(src);
                if (cg) {
                    thumb = [UIImage imageWithCGImage:cg];
                    CGImageRelease(cg);
                }
            }
        } else {
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
            AVAssetImageGenerator *gen = [[AVAssetImageGenerator alloc] initWithAsset:asset];
            gen.appliesPreferredTrackTransform = YES;
            gen.maximumSize = CGSizeMake(240, 240);
            CGImageRef cg = [gen copyCGImageAtTime:kCMTimeZero actualTime:NULL error:nil];
            if (cg) {
                thumb = [UIImage imageWithCGImage:cg];
                CGImageRelease(cg);
            }
        }

        if (thumb) {
            [_thumbCache setObject:thumb forKey:path];
            dispatch_async(dispatch_get_main_queue(), ^{
                VCamThumbCell *strongCell = weakCell;
                if (strongCell && [strongCell.representedPath isEqualToString:path]) {
                    strongCell.imageView.image = thumb;
                }
            });
        }
    }];

    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    NSURL *url = _mediaURLs[indexPath.item];
    void (^cb)(NSURL *) = self.onSelectFileURL;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(url);
    }];
}

@end
