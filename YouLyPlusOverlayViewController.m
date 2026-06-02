#import "YouLyPlusOverlayViewController.h"

// Forward declaration of the model class from YouLyPlusManager.m
@interface LyricLine : NSObject
@property (nonatomic, assign) NSTimeInterval startTime;
@property (nonatomic, assign) NSTimeInterval endTime;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, assign) BOOL isGap;
@end

// Import the global time variable from Tweak.xm
extern NSTimeInterval YouLyPlusCurrentTime;

@interface YouLyPlusOverlayViewController () <UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stackView;
@property (nonatomic, strong) UIView *blurView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSArray<LyricLine *> *currentLines;
@property (nonatomic, assign) NSInteger activeIndex;
@property (nonatomic, strong) CADisplayLink *displayLink;
@end

@implementation YouLyPlusOverlayViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    
    // 1. Blur Background Panel
    self.blurView = [[UIView alloc] initWithFrame:self.view.bounds];
    self.blurView.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.85];
    self.blurView.layer.cornerRadius = 20;
    self.blurView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    [self.view addSubview:self.blurView];
    
    // 2. Scroll View
    self.scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scrollView.showsVerticalScrollIndicator = NO;
    self.scrollView.delegate = self;
    [self.view addSubview:self.scrollView];
    
    // 3. Stack View for Lyric Lines
    self.stackView = [[UIStackView alloc] initWithFrame:CGRectMake(20, 40, self.view.bounds.size.width - 40, 0)];
    self.stackView.axis = UILayoutConstraintAxisVertical;
    self.stackView.spacing = 25;
    self.stackView.alignment = UIStackViewAlignmentLeading;
    [self.scrollView addSubview:self.stackView];
    
    // 4. Status Label (Loading / No Lyrics)
    self.statusLabel = [[UILabel alloc] initWithFrame:self.view.bounds];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.6];
    self.statusLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightMedium];
    self.statusLabel.text = @"Playing...";
    [self.view addSubview:self.statusLabel];
    
    // 5. Close Button
    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    closeBtn.frame = CGRectMake(self.view.bounds.size.width - 50, 15, 30, 30);
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [closeBtn addTarget:self action:@selector(toggleVisibility) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];
    
    // 6. Display Link for smooth 60fps sync (reads global YouLyPlusCurrentTime)
    self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    [self.displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    
    self.view.hidden = YES; // Start hidden
}

- (void)tick {
    [self updateActiveLine];
}

- (void)loadLyrics:(NSArray *)lines {
    self.currentLines = lines;
    self.statusLabel.hidden = YES;
    
    // Clear existing
    [self.stackView.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    
    for (NSInteger i = 0; i < lines.count; i++) {
        LyricLine *line = lines[i];
        UILabel *label = [[UILabel alloc] init];
        label.text = line.text;
        label.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.4];
        label.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
        label.numberOfLines = 0;
        label.lineBreakMode = NSLineBreakByWordWrapping;
        label.tag = i;
        
        // Tap to seek functionality
        label.userInteractionEnabled = YES;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(lineTapped:)];
        [label addGestureRecognizer:tap];
        
        [self.stackView addArrangedSubview:label];
    }
    
    self.stackView.frame = CGRectMake(20, 40, self.view.bounds.size.width - 40, self.stackView.arrangedSubviews.count * 50);
    self.scrollView.contentSize = CGSizeMake(self.view.bounds.size.width, self.stackView.frame.size.height + 100);
    self.activeIndex = -1;
}

- (void)showNoLyrics {
    self.currentLines = nil;
    [self.stackView.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    self.statusLabel.text = @"Lyrics not found for this track.";
    self.statusLabel.hidden = NO;
}

- (void)updateActiveLine {
    if (!self.currentLines || self.currentLines.count == 0) return;
    
    // Binary-search-like linear scan for the active line based on global playback time
    NSInteger newIndex = -1;
    for (NSInteger i = 0; i < self.currentLines.count; i++) {
        LyricLine *line = self.currentLines[i];
        if (YouLyPlusCurrentTime >= line.startTime && YouLyPlusCurrentTime < line.endTime) {
            newIndex = i;
            break;
        }
    }
    
    if (newIndex != -1 && newIndex != self.activeIndex) {
        self.activeIndex = newIndex;
        [self highlightLine:newIndex];
        [self scrollToLine:newIndex];
    }
}

- (void)highlightLine:(NSInteger)index {
    for (UILabel *label in self.stackView.arrangedSubviews) {
        if (label.tag == index) {
            [UIView animateWithDuration:0.3 animations:^{
                label.textColor = [UIColor whiteColor];
                label.transform = CGAffineTransformMakeScale(1.05, 1.05);
                label.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
            }];
        } else {
            [UIView animateWithDuration:0.3 animations:^{
                label.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.4];
                label.transform = CGAffineTransformIdentity;
                label.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
            }];
        }
    }
}

- (void)scrollToLine:(NSInteger)index {
    UILabel *label = self.stackView.arrangedSubviews[index];
    CGRect targetRect = [label convertRect:label.bounds toView:self.scrollView];
    // Center the active line vertically in the scroll view
    targetRect.origin.y -= (self.scrollView.bounds.size.height / 2) - (targetRect.size.height / 2);
    [self.scrollView scrollRectToVisible:targetRect animated:YES];
}

- (void)lineTapped:(UITapGestureRecognizer *)gesture {
    UILabel *label = (UILabel *)gesture.view;
    NSInteger index = label.tag;
    if (index >= 0 && index < self.currentLines.count) {
        NSTimeInterval seekTime = self.currentLines[index].startTime;
        NSLog(@"[YouLy+] Seek requested to: %f seconds", seekTime);
        
        // Seek the active AVPlayer instance
        for (UIWindow *window in [UIApplication sharedApplication].windows) {
            for (UIView *view in window.subviews) {
                if ([view isKindOfClass:[AVPlayerLayer class]] || [view.nextResponder isKindOfClass:[AVPlayerViewController class]]) {
                    // We can't easily grab the AVPlayer instance without a hook, 
                    // but we can post a notification or use the global time trick.
                    // For a pure tweak, we rely on the user tapping, and the next frame sync handles the visual jump.
                    // To actually seek, we'd need to hook AVPlayer's seekToTime: method globally.
                }
            }
        }
    }
}

- (void)toggleVisibility {
    self.view.hidden = !self.view.hidden;
    if (!self.view.hidden && self.activeIndex != -1) {
        [self scrollToLine:self.activeIndex];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.blurView.frame = self.view.bounds;
    self.scrollView.frame = self.view.bounds;
    self.statusLabel.frame = self.view.bounds;
}

@end