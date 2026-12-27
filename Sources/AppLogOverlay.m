//
//  AppLogOverlay.m
//  Optional in-app overlay (only when AppLog.cfg has overlay=1).
//  Adds a small floating "LOG" button. Tapping it opens a scrollable log
//  viewer with Copy and Close buttons.
//

#import "AppLog.h"
#import <QuartzCore/QuartzCore.h>

static UIButton *gOverlayButton = nil;
static BOOL gViewerShowing = NO;

#pragma mark - Log viewer

@interface ALOverlayViewController : UIViewController
@property (nonatomic, copy) NSString *logPath;
- (void)al_refreshText;
- (void)al_copy;
- (void)al_close;
@end

@implementation ALOverlayViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"AppLog";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UITextView *tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    tv.tag = 1001;
    tv.editable = NO;
    tv.selectable = YES;
    tv.alwaysBounceVertical = YES;
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.font = [UIFont monospacedSystemFontOfSize:11.0 weight:UIFontWeightRegular];
    [self.view addSubview:tv];

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Close"
                                                                            style:UIBarButtonItemStyleDone
                                                                           target:self
                                                                           action:@selector(al_close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Copy"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(al_copy)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self al_refreshText];
}

- (void)al_refreshText {
    UIView *v = [self.view viewWithTag:1001];
    if (![v isKindOfClass:[UITextView class]]) return;
    UITextView *tv = (UITextView *)v;

    NSString *text = [NSString stringWithContentsOfFile:self.logPath encoding:NSUTF8StringEncoding error:NULL];
    if (text == nil) {
        NSData *d = [NSData dataWithContentsOfFile:self.logPath];
        if (d != nil) text = [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
    }
    if (text == nil || text.length == 0) text = @"(log file is empty or not readable)";
    const NSUInteger maxChars = 200000;
    if (text.length > maxChars) {
        text = [@"... (showing the end of the log) ...\n" stringByAppendingString:[text substringFromIndex:text.length - maxChars]];
    }
    tv.text = text;
    if (text.length > 0) {
        [tv scrollRangeToVisible:NSMakeRange(text.length - 1, 1)];
    }
}

- (void)al_copy {
    UIView *v = [self.view viewWithTag:1001];
    NSString *text = ([v isKindOfClass:[UITextView class]] ? ((UITextView *)v).text : nil) ?: @"";
    [UIPasteboard generalPasteboard].string = text;
    self.navigationItem.rightBarButtonItem.title = @"Copied";
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        weakSelf.navigationItem.rightBarButtonItem.title = @"Copy";
    });
}

- (void)al_close {
    [self dismissViewControllerAnimated:YES completion:^{
        gViewerShowing = NO;
    }];
}

@end

#pragma mark - Overlay button

@interface ALOverlay : NSObject
+ (UIWindow *)al_keyWindow;
+ (void)attachIfNeeded;
+ (void)tap;
+ (void)showViewer;
+ (void)scheduleAttachWithRetries:(NSInteger)retries;
@end

@implementation ALOverlay

+ (UIWindow *)al_keyWindow {
    UIWindow *first = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (first == nil) first = w;
            if (w.isKeyWindow) return w;
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (first == nil) first = w;
        if (w.isKeyWindow) return w;
    }
#pragma clang diagnostic pop
    return first;
}

+ (void)scheduleAttachWithRetries:(NSInteger)retries {
    if (!gOverlayEnabled) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            [ALOverlay attachIfNeeded];
            if (gOverlayButton.superview == nil && retries > 0) {
                [ALOverlay scheduleAttachWithRetries:retries - 1];
            }
        } @catch (__unused NSException *e) { }
    });
}

+ (void)attachIfNeeded {
    if (gOverlayButton != nil && gOverlayButton.superview != nil) return;
    UIWindow *window = [self al_keyWindow];
    if (window == nil) return;

    CGFloat side = 52.0;
    CGFloat width = window.bounds.size.width;
    if (width <= 0.0) width = [UIScreen mainScreen].bounds.size.width;
    CGFloat x = width - side - 10.0;
    if (x < 10.0) x = 10.0;

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(x, 70.0, side, side);
    btn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
    [btn setTitle:@"LOG" forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.6];
    btn.layer.cornerRadius = side / 2.0;
    btn.clipsToBounds = YES;
    btn.accessibilityLabel = @"Open AppLog viewer";
    [btn addTarget:self action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
    [window addSubview:btn];
    gOverlayButton = btn;
    ALLog(@"[UI] overlay button added");
}

+ (void)tap {
    @try {
        [self showViewer];
    } @catch (__unused NSException *e) { }
}

+ (void)showViewer {
    if (gViewerShowing) return;
    UIWindow *window = [self al_keyWindow];
    UIViewController *top = window.rootViewController;
    while (top.presentedViewController != nil) top = top.presentedViewController;
    if (top == nil) return;

    ALOverlayViewController *vc = [[ALOverlayViewController alloc] init];
    vc.logPath = gLogPath;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    gViewerShowing = YES;
    [top presentViewController:nav animated:YES completion:nil];
}

@end

void ALScheduleOverlayIfEnabled(void) {
    if (!gOverlayEnabled) return;
    @try {
        [ALOverlay scheduleAttachWithRetries:5];
    } @catch (__unused NSException *e) { }
}
