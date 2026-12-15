#import "AetherRootListController.h"
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <spawn.h>

#define kPrefsPath @"/var/jb/var/mobile/Library/Preferences/com.aether.tweak.plist"
#define kPrefsChangedNotification CFSTR("com.aether.tweak/prefsChanged")

extern char **environ;

@interface PSListController (AetherTable)
- (UITableView *)table;
@end

@implementation AetherRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    UIColor *accent = [UIColor colorWithRed:0.42 green:0.36 blue:0.91 alpha:1.0];
    [UISwitch appearanceWhenContainedInInstancesOfClasses:@[[self class]]].onTintColor = accent;
    self.view.tintColor = accent;

    UIBarButtonItem *respringBtn = [[UIBarButtonItem alloc] initWithTitle:@"Respring"
                                                                    style:UIBarButtonItemStyleDone
                                                                   target:self
                                                                   action:@selector(confirmRespring)];
    respringBtn.tintColor = accent;
    self.navigationItem.rightBarButtonItem = respringBtn;

    [self setupHeaderBanner];
}

- (void)setupHeaderBanner {
    CGFloat width = [UIScreen mainScreen].bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 168)];
    header.backgroundColor = [UIColor clearColor];

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16, 14, width - 32, 140)];
    card.layer.cornerRadius = 22.0;
    card.layer.masksToBounds = YES;
    card.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    CAGradientLayer *grad = [CAGradientLayer layer];
    grad.frame = card.bounds;
    grad.colors = @[
        (id)[UIColor colorWithRed:0.07 green:0.09 blue:0.19 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.42 green:0.36 blue:0.91 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.00 green:0.82 blue:1.00 alpha:1.0].CGColor
    ];
    grad.startPoint = CGPointMake(0.0, 0.0);
    grad.endPoint = CGPointMake(1.0, 1.0);
    [card.layer insertSublayer:grad atIndex:0];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(24, 30, card.bounds.size.width - 48, 40)];
    title.text = @"AETHER";
    title.font = [UIFont systemFontOfSize:32 weight:UIFontWeightHeavy];
    title.textColor = [UIColor whiteColor];
    [card addSubview:title];

    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(24, 72, card.bounds.size.width - 48, 22)];
    subtitle.text = @"Aesthetics • Gestures • Smart Power";
    subtitle.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    subtitle.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.88];
    [card addSubview:subtitle];

    UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(24, 102, 170, 22)];
    badge.text = @"  v1.0.0 • Rootless arm64";
    badge.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightSemibold];
    badge.textColor = [UIColor whiteColor];
    badge.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.28];
    badge.layer.cornerRadius = 11;
    badge.layer.masksToBounds = YES;
    [card addSubview:badge];

    [header addSubview:card];
    [self table].tableHeaderView = header;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return nil;
    return settings[key] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;

    NSString *dir = [kPrefsPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];

    NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithContentsOfFile:kPrefsPath] ?: [NSMutableDictionary dictionary];
    settings[key] = value;
    [settings writeToFile:kPrefsPath atomically:YES];

    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        kPrefsChangedNotification,
        NULL,
        NULL,
        true
    );
}

- (void)confirmRespring {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Respring"
                                                                   message:@"Применить изменения через перезапуск SpringBoard?"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [alert addAction:[UIAlertAction actionWithTitle:@"Respring"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        pid_t pid;
        const char *args[] = {"sbreload", NULL};
        posix_spawn(&pid, "/var/jb/usr/bin/sbreload", NULL, NULL, (char *const *)args, environ);
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
