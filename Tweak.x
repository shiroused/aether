#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <mach/mach.h>
#import <dlfcn.h>

#define kPrefsPath @"/var/jb/var/mobile/Library/Preferences/com.aether.tweak.plist"
#define kPrefsChangedNotification CFSTR("com.aether.tweak/prefsChanged")

typedef mach_port_t io_object_t;
typedef io_object_t io_service_t;
typedef io_object_t io_registry_entry_t;

typedef CFMutableDictionaryRef (*IOServiceMatching_t)(const char *name);
typedef io_service_t (*IOServiceGetMatchingService_t)(mach_port_t masterPort, CFDictionaryRef matching);
typedef kern_return_t (*IORegistryEntryCreateCFProperties_t)(io_registry_entry_t entry, CFMutableDictionaryRef *properties, CFAllocatorRef allocator, uint32_t options);
typedef kern_return_t (*IOObjectRelease_t)(io_object_t object);

@interface SpringBoard : UIApplication
- (void)_simulateLockButtonPress;
@end

@interface _CDBatterySaver : NSObject
+ (instancetype)batterySaver;
- (BOOL)setPowerMode:(long long)mode error:(NSError **)error;
- (long long)getPowerMode;
@end

@interface PLPlatterView : UIView
@end

@interface _UIStatusBar : UIView
@end

@interface CSCoverSheetViewController : UIViewController
@end

@interface SBHomeScreenViewController : UIViewController
@end

static BOOL kEnabled = YES;

static BOOL kEdgeGlowEnabled = YES;
static BOOL kEdgeGlowOnCharge = YES;
static BOOL kEdgeGlowOnNotif = YES;
static NSInteger kEdgeGlowTheme = 0;
static CGFloat kEdgeGlowWidth = 5.0;

static BOOL kPillEnabled = YES;
static BOOL kRoundedBannersEnabled = YES;
static CGFloat kBannerCornerRadius = 22.0;

static BOOL kStatusBarSwipeEnabled = YES;
static BOOL kDoubleTapLockEnabled = YES;
static BOOL kHapticsEnabled = YES;
static NSInteger kHapticStrength = 1;

static BOOL kBatteryTelemetryEnabled = YES;
static BOOL kAutoLPMEnabled = YES;
static NSInteger kAutoLPMThreshold = 20;

static void triggerHaptic(void) {
    if (!kEnabled || !kHapticsEnabled) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIImpactFeedbackStyle style = UIImpactFeedbackStyleMedium;
        if (kHapticStrength == 0) style = UIImpactFeedbackStyleLight;
        else if (kHapticStrength == 2) style = UIImpactFeedbackStyleHeavy;
        UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
        [gen prepare];
        [gen impactOccurred];
    });
}

typedef struct {
    double temperatureC;
    double watts;
    BOOL isCharging;
    BOOL valid;
} AetherBatteryStats;

static AetherBatteryStats readBatteryStats(void) {
    AetherBatteryStats stats = {0.0, 0.0, NO, NO};

    static IOServiceMatching_t fnMatching = NULL;
    static IOServiceGetMatchingService_t fnGetService = NULL;
    static IORegistryEntryCreateCFProperties_t fnCreateProps = NULL;
    static IOObjectRelease_t fnRelease = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        if (handle) {
            fnMatching = (IOServiceMatching_t)dlsym(handle, "IOServiceMatching");
            fnGetService = (IOServiceGetMatchingService_t)dlsym(handle, "IOServiceGetMatchingService");
            fnCreateProps = (IORegistryEntryCreateCFProperties_t)dlsym(handle, "IORegistryEntryCreateCFProperties");
            fnRelease = (IOObjectRelease_t)dlsym(handle, "IOObjectRelease");
        }
    });

    if (!fnMatching || !fnGetService || !fnCreateProps || !fnRelease) return stats;

    io_service_t service = fnGetService(0, fnMatching("AppleSmartBattery"));
    if (!service) return stats;

    CFMutableDictionaryRef props = NULL;
    if (fnCreateProps(service, &props, kCFAllocatorDefault, 0) == 0 && props) {
        NSDictionary *dict = (__bridge_transfer NSDictionary *)props;
        NSNumber *temp = dict[@"Temperature"];
        NSNumber *voltage = dict[@"Voltage"];
        NSNumber *amperage = dict[@"InstantAmperage"];
        NSNumber *charging = dict[@"IsCharging"];

        if (temp) {
            stats.temperatureC = [temp doubleValue] / 100.0;
            stats.valid = YES;
        }
        if (voltage && amperage) {
            double v = [voltage doubleValue] / 1000.0;
            double a = fabs([amperage doubleValue]) / 1000.0;
            stats.watts = v * a;
        }
        stats.isCharging = [charging boolValue];
    }
    fnRelease(service);
    return stats;
}

static void applyAutoLowPowerMode(void) {
    if (!kEnabled || !kAutoLPMEnabled) return;
    UIDevice *dev = [UIDevice currentDevice];
    if (!dev.isBatteryMonitoringEnabled) dev.batteryMonitoringEnabled = YES;

    float level = dev.batteryLevel;
    if (level < 0) return;

    NSInteger pct = (NSInteger)llroundf(level * 100.0f);
    BOOL isCharging = (dev.batteryState == UIDeviceBatteryStateCharging || dev.batteryState == UIDeviceBatteryStateFull);

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dlopen("/System/Library/PrivateFrameworks/CoreDuet.framework/CoreDuet", RTLD_LAZY);
    });

    Class saverCls = NSClassFromString(@"_CDBatterySaver");
    if (!saverCls) return;
    _CDBatterySaver *saver = [saverCls batterySaver];
    if (!saver) return;

    if (!isCharging && pct <= kAutoLPMThreshold && [saver getPowerMode] == 0) {
        [saver setPowerMode:1 error:nil];
    } else if (isCharging && pct >= MIN(95, kAutoLPMThreshold + 10) && [saver getPowerMode] == 1) {
        [saver setPowerMode:0 error:nil];
    }
}

@interface AetherOverlayWindow : UIWindow
@property (nonatomic, strong) CAGradientLayer *glowGradient;
@property (nonatomic, strong) CAShapeLayer *glowMask;
@property (nonatomic, strong) UIView *pillView;
@property (nonatomic, strong) UILabel *pillLabel;
@property (nonatomic, strong) NSTimer *telemetryTimer;
+ (instancetype)sharedInstance;
- (void)refreshAppearance;
- (void)pulseEdgeGlowForDuration:(NSTimeInterval)duration;
- (void)showPillMessage:(NSString *)text duration:(NSTimeInterval)duration;
@end

@implementation AetherOverlayWindow

+ (instancetype)sharedInstance {
    static AetherOverlayWindow *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGRect bounds = [UIScreen mainScreen].bounds;
        shared = [[AetherOverlayWindow alloc] initWithFrame:bounds];
    });
    return shared;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.windowLevel = UIWindowLevelStatusBar + 50.0;
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.hidden = NO;

        [self setupGlowLayer];
        [self setupPillView];

        [[UIDevice currentDevice] setBatteryMonitoringEnabled:YES];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(batteryStateChanged)
                                                     name:UIDeviceBatteryStateDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(batteryLevelChanged)
                                                     name:UIDeviceBatteryLevelDidChangeNotification
                                                   object:nil];

        self.telemetryTimer = [NSTimer scheduledTimerWithTimeInterval:4.0
                                                               target:self
                                                             selector:@selector(updateTelemetryPill)
                                                             userInfo:nil
                                                              repeats:YES];
        [self refreshAppearance];
    }
    return self;
}

- (BOOL)_ignoresHitTest {
    return YES;
}

- (NSArray *)colorsForTheme:(NSInteger)theme {
    switch (theme) {
        case 1:
            return @[
                (id)[UIColor colorWithRed:1.0 green:0.35 blue:0.37 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:1.0 green:0.78 blue:0.20 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:1.0 green:0.35 blue:0.37 alpha:1.0].CGColor
            ];
        case 2:
            return @[
                (id)[UIColor colorWithRed:0.00 green:0.95 blue:0.65 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.00 green:0.68 blue:1.00 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.00 green:0.95 blue:0.65 alpha:1.0].CGColor
            ];
        default:
            return @[
                (id)[UIColor colorWithRed:0.42 green:0.36 blue:0.91 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.00 green:0.82 blue:1.00 alpha:1.0].CGColor,
                (id)[UIColor colorWithRed:0.98 green:0.22 blue:0.68 alpha:1.0].CGColor
            ];
    }
}

- (void)setupGlowLayer {
    self.glowGradient = [CAGradientLayer layer];
    self.glowGradient.frame = self.bounds;
    self.glowGradient.startPoint = CGPointMake(0, 0);
    self.glowGradient.endPoint = CGPointMake(1, 1);
    self.glowGradient.opacity = 0.0;

    self.glowMask = [CAShapeLayer layer];
    self.glowMask.fillColor = [UIColor clearColor].CGColor;
    self.glowMask.strokeColor = [UIColor whiteColor].CGColor;

    self.glowGradient.mask = self.glowMask;
    [self.layer addSublayer:self.glowGradient];
}

- (void)setupPillView {
    CGFloat w = 156.0;
    CGFloat h = 24.0;
    CGFloat x = (self.bounds.size.width - w) / 2.0;
    CGFloat y = 26.0;

    self.pillView = [[UIView alloc] initWithFrame:CGRectMake(x, y, w, h)];
    self.pillView.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.88];
    self.pillView.layer.cornerRadius = h / 2.0;
    self.pillView.layer.borderWidth = 0.8;
    self.pillView.layer.borderColor = [[UIColor colorWithRed:0.42 green:0.36 blue:0.91 alpha:0.65] CGColor];
    self.pillView.layer.shadowColor = [UIColor blackColor].CGColor;
    self.pillView.layer.shadowOpacity = 0.35;
    self.pillView.layer.shadowRadius = 8.0;
    self.pillView.layer.shadowOffset = CGSizeMake(0, 3);
    self.pillView.alpha = 0.0;

    self.pillLabel = [[UILabel alloc] initWithFrame:CGRectInset(self.pillView.bounds, 10, 0)];
    self.pillLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.0 weight:UIFontWeightSemibold];
    self.pillLabel.textColor = [UIColor whiteColor];
    self.pillLabel.textAlignment = NSTextAlignmentCenter;
    self.pillLabel.text = @"Aether";

    [self.pillView addSubview:self.pillLabel];
    [self addSubview:self.pillView];
}

- (void)refreshAppearance {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.hidden = !kEnabled;
        if (!kEnabled) return;

        self.glowGradient.colors = [self colorsForTheme:kEdgeGlowTheme];
        self.glowMask.lineWidth = MAX(2.0, kEdgeGlowWidth * 2.0);
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:12.0];
        self.glowMask.path = path.CGPath;

        UIDeviceBatteryState state = [UIDevice currentDevice].batteryState;
        BOOL charging = (state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull);

        if (kEdgeGlowEnabled && kEdgeGlowOnCharge && charging) {
            [self setContinuousGlow:YES];
        } else {
            [self setContinuousGlow:NO];
        }

        [self updateTelemetryPill];
        applyAutoLowPowerMode();
    });
}

- (void)setContinuousGlow:(BOOL)active {
    [self.glowGradient removeAnimationForKey:@"aetherPulse"];
    if (active) {
        self.glowGradient.opacity = 0.9;
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue = @(0.35);
        pulse.toValue = @(0.95);
        pulse.duration = 1.6;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        [self.glowGradient addAnimation:pulse forKey:@"aetherPulse"];
    } else {
        self.glowGradient.opacity = 0.0;
    }
}

- (void)pulseEdgeGlowForDuration:(NSTimeInterval)duration {
    if (!kEnabled || !kEdgeGlowEnabled) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self setContinuousGlow:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIDeviceBatteryState st = [UIDevice currentDevice].batteryState;
            BOOL keep = kEdgeGlowOnCharge && (st == UIDeviceBatteryStateCharging || st == UIDeviceBatteryStateFull);
            if (!keep) [self setContinuousGlow:NO];
        });
    });
}

- (void)showPillMessage:(NSString *)text duration:(NSTimeInterval)duration {
    if (!kEnabled || !kPillEnabled) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.pillLabel.text = text;
        self.pillView.transform = CGAffineTransformMakeScale(0.82, 0.82);
        [UIView animateWithDuration:0.35
                              delay:0
             usingSpringWithDamping:0.65
              initialSpringVelocity:0.8
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
            self.pillView.alpha = 1.0;
            self.pillView.transform = CGAffineTransformIdentity;
        } completion:nil];

        if (duration > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self updateTelemetryPill];
            });
        }
    });
}

- (void)updateTelemetryPill {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!kEnabled || !kPillEnabled || !kBatteryTelemetryEnabled) {
            [UIView animateWithDuration:0.25 animations:^{
                self.pillView.alpha = 0.0;
            }];
            return;
        }

        AetherBatteryStats stats = readBatteryStats();
        if (!stats.valid) return;

        NSString *icon = stats.isCharging ? @"⚡" : @"🔋";
        self.pillLabel.text = [NSString stringWithFormat:@"%@ %.1fW • %.1f°C", icon, stats.watts, stats.temperatureC];

        if (self.pillView.alpha < 0.99) {
            [UIView animateWithDuration:0.3 animations:^{
                self.pillView.alpha = 1.0;
            }];
        }
    });
}

- (void)batteryStateChanged {
    [self refreshAppearance];
    UIDeviceBatteryState st = [UIDevice currentDevice].batteryState;
    if (st == UIDeviceBatteryStateCharging) {
        triggerHaptic();
        AetherBatteryStats stats = readBatteryStats();
        [self showPillMessage:[NSString stringWithFormat:@"⚡ Charging %.1fW", stats.watts] duration:3.0];
    }
}

- (void)batteryLevelChanged {
    applyAutoLowPowerMode();
}

@end

static void loadPrefs(void) {
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
    if (!prefs) prefs = @{};

    kEnabled = prefs[@"enabled"] ? [prefs[@"enabled"] boolValue] : YES;

    kEdgeGlowEnabled = prefs[@"edgeGlowEnabled"] ? [prefs[@"edgeGlowEnabled"] boolValue] : YES;
    kEdgeGlowOnCharge = prefs[@"edgeGlowOnCharge"] ? [prefs[@"edgeGlowOnCharge"] boolValue] : YES;
    kEdgeGlowOnNotif = prefs[@"edgeGlowOnNotif"] ? [prefs[@"edgeGlowOnNotif"] boolValue] : YES;
    kEdgeGlowTheme = prefs[@"edgeGlowTheme"] ? [prefs[@"edgeGlowTheme"] integerValue] : 0;
    kEdgeGlowWidth = prefs[@"edgeGlowWidth"] ? [prefs[@"edgeGlowWidth"] floatValue] : 5.0;

    kPillEnabled = prefs[@"pillEnabled"] ? [prefs[@"pillEnabled"] boolValue] : YES;
    kRoundedBannersEnabled = prefs[@"roundedBannersEnabled"] ? [prefs[@"roundedBannersEnabled"] boolValue] : YES;
    kBannerCornerRadius = prefs[@"bannerCornerRadius"] ? [prefs[@"bannerCornerRadius"] floatValue] : 22.0;

    kStatusBarSwipeEnabled = prefs[@"statusBarSwipeEnabled"] ? [prefs[@"statusBarSwipeEnabled"] boolValue] : YES;
    kDoubleTapLockEnabled = prefs[@"doubleTapLockEnabled"] ? [prefs[@"doubleTapLockEnabled"] boolValue] : YES;
    kHapticsEnabled = prefs[@"hapticsEnabled"] ? [prefs[@"hapticsEnabled"] boolValue] : YES;
    kHapticStrength = prefs[@"hapticStrength"] ? [prefs[@"hapticStrength"] integerValue] : 1;

    kBatteryTelemetryEnabled = prefs[@"batteryTelemetryEnabled"] ? [prefs[@"batteryTelemetryEnabled"] boolValue] : YES;
    kAutoLPMEnabled = prefs[@"autoLPMEnabled"] ? [prefs[@"autoLPMEnabled"] boolValue] : YES;
    kAutoLPMThreshold = prefs[@"autoLPMThreshold"] ? [prefs[@"autoLPMThreshold"] integerValue] : 20;

    [[AetherOverlayWindow sharedInstance] refreshAppearance];
}

static void prefsChangedCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    loadPrefs();
}

%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [AetherOverlayWindow sharedInstance];
        loadPrefs();
    });
}

%end

%hook PLPlatterView

- (void)layoutSubviews {
    %orig;
    if (kEnabled && kRoundedBannersEnabled) {
        self.layer.cornerRadius = kBannerCornerRadius;
        self.layer.masksToBounds = YES;
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window && kEnabled && kEdgeGlowEnabled && kEdgeGlowOnNotif) {
        [[AetherOverlayWindow sharedInstance] pulseEdgeGlowForDuration:2.5];
    }
}

%end

%hook _UIStatusBar

- (void)didMoveToWindow {
    %orig;
    if (self.window && !objc_getAssociatedObject(self, @selector(aether_handleBrightnessPan:))) {
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(aether_handleBrightnessPan:)];
        [self addGestureRecognizer:pan];
        objc_setAssociatedObject(self, @selector(aether_handleBrightnessPan:), pan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%new
- (void)aether_handleBrightnessPan:(UIPanGestureRecognizer *)pan {
    if (!kEnabled || !kStatusBarSwipeEnabled) return;
    CGPoint translation = [pan translationInView:self];
    CGFloat delta = translation.x / MAX(1.0, self.bounds.size.width);

    if (pan.state == UIGestureRecognizerStateBegan) {
        triggerHaptic();
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGFloat nextVal = MIN(1.0, MAX(0.0, [UIScreen mainScreen].brightness + delta));
        [UIScreen mainScreen].brightness = nextVal;
        [pan setTranslation:CGPointZero inView:self];

        NSInteger pct = (NSInteger)llround(nextVal * 100.0);
        [[AetherOverlayWindow sharedInstance] showPillMessage:[NSString stringWithFormat:@"☀️ Brightness %ld%%", (long)pct] duration:1.5];
    }
}

%end

%hook SBHomeScreenViewController

- (void)viewDidLoad {
    %orig;
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(aether_handleDoubleTapLock:)];
    doubleTap.numberOfTapsRequired = 2;
    doubleTap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:doubleTap];
}

%new
- (void)aether_handleDoubleTapLock:(UITapGestureRecognizer *)tap {
    if (!kEnabled || !kDoubleTapLockEnabled) return;
    triggerHaptic();
    SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
    if ([sb respondsToSelector:@selector(_simulateLockButtonPress)]) {
        [sb _simulateLockButtonPress];
    }
}

%end

%hook CSCoverSheetViewController

- (void)viewDidLoad {
    %orig;
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(aether_handleLockScreenDoubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    doubleTap.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:doubleTap];
}

%new
- (void)aether_handleLockScreenDoubleTap:(UITapGestureRecognizer *)tap {
    if (!kEnabled || !kDoubleTapLockEnabled) return;
    triggerHaptic();
    SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
    if ([sb respondsToSelector:@selector(_simulateLockButtonPress)]) {
        [sb _simulateLockButtonPress];
    }
}

%end

%ctor {
    CFNotificationCenterAddObserver(
        CFNotificationCenterGetDarwinNotifyCenter(),
        NULL,
        prefsChangedCallback,
        kPrefsChangedNotification,
        NULL,
        CFNotificationSuspensionBehaviorDeliverImmediately
    );
    loadPrefs();
}
