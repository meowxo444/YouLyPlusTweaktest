#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>
#import "YouLyPlusManager.h"
#import "YouLyPlusOverlayViewController.h"

// Global state
NSTimeInterval YouLyPlusCurrentTime = 0.0;
static BOOL isSongPlaying = NO;
static YouLyPlusOverlayViewController *lyricsOverlay = nil;
static UIButton *fabButton = nil;

// Global toggle function bridging both buttons to the overlay
void YouLyPlus_ToggleOverlay() {
    if (lyricsOverlay) {
        [lyricsOverlay toggleVisibility];
    }
}

// ============================================================================
// 1. Hook MPNowPlayingInfoCenter (Metadata & State Tracking)
// ============================================================================
%hook MPNowPlayingInfoCenter

- (void)setNowPlayingInfo:(NSDictionary *)info {
    %orig;
    
    BOOL wasPlaying = isSongPlaying;
    isSongPlaying = (info != nil && info[MPMediaItemPropertyTitle] != nil);
    
    if (isSongPlaying) {
        NSString *title = info[MPMediaItemPropertyTitle];
        NSString *artist = info[MPMediaItemPropertyArtist];
        NSString *album = info[MPMediaItemPropertyAlbumTitle];
        NSNumber *duration = info[MPMediaItemPropertyPlaybackDuration];
        
        NSLog(@"[YouLy+] 🎵 Song Changed: %@ - %@", artist, title);
        
        [[YouLyPlusManager sharedManager] fetchLyricsForTitle:title 
                                                       artist:artist 
                                                        album:album ?: @"" 
                                                     duration:duration.floatValue 
                                                   completion:^(NSArray *lines, NSString *source) {
            if (lines.count > 0) {
                NSLog(@"[YouLy+] ✅ Loaded lyrics from %@", source);
                dispatch_async(dispatch_get_main_queue(), ^{
                    [lyricsOverlay loadLyrics:lines];
                });
            } else {
                NSLog(@"[YouLy+] ⚠️ No lyrics found.");
                dispatch_async(dispatch_get_main_queue(), ^{
                    [lyricsOverlay showNoLyrics];
                });
            }
        }];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (lyricsOverlay) [lyricsOverlay showNoLyrics];
        });
    }
}
%end

// ============================================================================
// 2. Hook AVPlayer (Frame-Perfect Sync)
// ============================================================================
%hook AVPlayer
- (CMTime)currentTime {
    CMTime time = %orig;
    if (CMTIME_IS_VALID(time)) {
        YouLyPlusCurrentTime = CMTimeGetSeconds(time);
    }
    return time;
}
%end

// ============================================================================
// 3. Native Navigation Bar Injection (UIKit Screens)
// ============================================================================
%hook UIViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self ylp_injectLyricsButton];
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [self ylp_injectLyricsButton];
}

%new
- (void)ylp_injectLyricsButton {
    if (!isSongPlaying) return;
    if ([self isKindOfClass:%c(YouLyPlusOverlayViewController)]) return;
    if (!self.navigationController) return; // Only inject if a nav bar is actually visible
    
    // Prevent duplicate buttons
    for (UIBarButtonItem *item in self.navigationItem.rightBarButtonItems) {
        if (item.tag == 8008) return;
    }
    
    // Create native-looking button with SF Symbol
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(0, 0, 30, 30);
    btn.tintColor = [UIColor whiteColor];
    
    UIImage *icon = [UIImage systemImageNamed:@"music.note.list"];
    if (!icon) icon = [UIImage systemImageNamed:@"music.mic"]; // Fallback for older iOS
    [btn setImage:icon forState:UIControlStateNormal];
    
    UIBarButtonItem *barItem = [[UIBarButtonItem alloc] initWithCustomView:btn];
    barItem.tag = 8008;
    
    [btn addTarget:self action:@selector(ylp_toggleLyricsFromNav) forControlEvents:UIControlEventTouchUpInside];
    
    NSMutableArray *items = [self.navigationItem.rightBarButtonItems mutableCopy] ?: [NSMutableArray array];
    [items insertObject:barItem atIndex:0];
    self.navigationItem.rightBarButtonItems = items;
}

%new
- (void)ylp_toggleLyricsFromNav {
    YouLyPlus_ToggleOverlay();
}

%end

// ============================================================================
// 4. Floating Action Button (Fallback for SwiftUI/Full-Screen Views)
// ============================================================================
%hook UIApplication

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    BOOL orig = %orig;
    
    [YouLyPlusManager sharedManager];
    
    // 1. Overlay Window
    UIWindow *overlayWindow = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    overlayWindow.windowLevel = UIWindowLevelAlert + 1;
    overlayWindow.hidden = NO;
    overlayWindow.userInteractionEnabled = YES;
    overlayWindow.backgroundColor = [UIColor clearColor];
    
    lyricsOverlay = [[YouLyPlusOverlayViewController alloc] init];
    overlayWindow.rootViewController = lyricsOverlay;
    self.ylp_overlayWindow = overlayWindow;
    
    // 2. Floating Action Button (FAB)
    fabButton = [UIButton buttonWithType:UIButtonTypeCustom];
    fabButton.frame = CGRectMake([UIScreen mainScreen].bounds.size.width - 70, 
                                 [UIScreen mainScreen].bounds.size.height - 130, 
                                 50, 50);
    fabButton.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.7];
    fabButton.layer.cornerRadius = 25;
    fabButton.layer.borderWidth = 1;
    fabButton.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.15].CGColor;
    fabButton.layer.shadowColor = [UIColor blackColor].CGColor;
    fabButton.layer.shadowOffset = CGSizeMake(0, 4);
    fabButton.layer.shadowRadius = 8;
    fabButton.layer.shadowOpacity = 0.4;
    
    // Add native blur effect
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
    UIVisualEffectView *blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    blurView.frame = fabButton.bounds;
    blurView.layer.cornerRadius = 25;
    blurView.clipsToBounds = YES;
    [fabButton insertSubview:blurView atIndex:0];
    
    // Icon
    UIImage *icon = [UIImage systemImageNamed:@"music.note.list"];
    [fabButton setImage:icon forState:UIControlStateNormal];
    fabButton.tintColor = [UIColor whiteColor];
    fabButton.imageEdgeInsets = UIEdgeInsetsMake(13, 13, 13, 13);
    
    [fabButton addTarget:self action:@selector(toggleLyricsOverlay) forControlEvents:UIControlEventTouchUpInside];
    
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *mainWindow = self.windows.firstObject;
        if (mainWindow) {
            [mainWindow addSubview:fabButton];
        }
    });
    
    return orig;
}

%new
- (void)toggleLyricsOverlay {
    YouLyPlus_ToggleOverlay();
}

%end

// Associated object to store the overlay window safely
static char kOverlayWindowKey;
@interface UIApplication (YouLyPlus)
@property (nonatomic, strong) UIWindow *ylp_overlayWindow;
@end
@implementation UIApplication (YouLyPlus)
- (UIWindow *)ylp_overlayWindow { return objc_getAssociatedObject(self, &kOverlayWindowKey); }
- (void)setYlp_overlayWindow:(UIWindow *)window { objc_setAssociatedObject(self, &kOverlayWindowKey, window, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
@end