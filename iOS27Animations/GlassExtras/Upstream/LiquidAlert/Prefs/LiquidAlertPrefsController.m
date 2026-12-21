#import "LiquidAlertPrefsHeaders.h"
#import "../Sources/LiquidAlertConfig.h"
#import "../Sources/LiquidAlertRuntime.h"
#import <notify.h>

@interface LiquidAlertPrefsController : PSListController
@end

// C99 前置声明
static NSMutableDictionary *LALoadMutablePrefs(void);
static void LASaveAndBroadcastPrefs(NSDictionary *dict);

static NSMutableDictionary *LALoadMutablePrefs(void) {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    CFStringRef domain = (__bridge CFStringRef)LA_PREFS_DOMAIN;
    CFPreferencesAppSynchronize(domain);
    CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        CFDictionaryRef existing = CFPreferencesCopyMultiple(keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFRelease(keys);
        if (existing) {
            [dict addEntriesFromDictionary:(__bridge_transfer NSDictionary *)existing];
        }
    }
    return dict;
}

static void LASaveAndBroadcastPrefs(NSDictionary *dict) {
    CFStringRef domain = (__bridge CFStringRef)LA_PREFS_DOMAIN;
    for (NSString *k in dict) {
        CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)dict[k], domain);
    }
    CFPreferencesAppSynchronize(domain);
    LAWriteConfigSnapshot(dict);
    notify_post(LA_NOTIFY_CHANGED);
}

static NSString *LAReadDesktopReport(void) {
    NSFileHandle *file=[NSFileHandle fileHandleForReadingAtPath:LA_DESKTOP_DIAGNOSTICS_PATH];
    if (!file) return nil;
    NSData *data=[file readDataUpToLength:LA_DESKTOP_DIAGNOSTICS_MAX_BYTES+1 error:nil];
    [file closeFile];
    if (!data.length || data.length>LA_DESKTOP_DIAGNOSTICS_MAX_BYTES) return nil;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

@interface LADesktopReportController : UIViewController
@property(nonatomic,copy) NSString *report;
@end

@implementation LADesktopReportController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"桌面弹窗诊断";
    self.view.backgroundColor=UIColor.systemBackgroundColor;
    UITextView *text=[[UITextView alloc] initWithFrame:CGRectZero];
    text.editable=NO;
    text.textColor=UIColor.labelColor;
    text.font=self.report.length ? [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular]
                                 : [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    text.text=self.report.length ? self.report : @"尚未读到 LiquidAlert 的诊断记录。请先开启桌面弹窗路径诊断，复现后重新打开本页。没有记录不代表弹窗已匹配。";
    text.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:text];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [text.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
        [text.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [text.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [text.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8]
    ]];
    if (self.report.length) self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]
        initWithTitle:@"复制结果" style:UIBarButtonItemStylePlain target:self action:@selector(copyReport)];
}

- (void)copyReport {
    if (!self.report.length) return;
    UIPasteboard.generalPasteboard.string=self.report;
    self.navigationItem.rightBarButtonItem.title=@"已复制";
}
@end

@implementation LiquidAlertPrefsController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [specifier propertyForKey:@"default"];
    NSDictionary *dict = LALoadMutablePrefs();
    id value = dict[key];
    return value ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;
    NSMutableDictionary *dict = LALoadMutablePrefs();
    if (value) {
        dict[key] = value;
    } else {
        [dict removeObjectForKey:key];
    }
    LASaveAndBroadcastPrefs(dict);
}

- (void)previewAlert:(PSSpecifier *)specifier {
    (void)specifier;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"移除“示例 App”？"
                                                                   message:@"“从主屏幕移除”会将 App 保留在 App 资源库中。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除 App"
                                              style:UIAlertActionStyleDestructive
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"从主屏幕移除"
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)previewInput:(PSSpecifier *)specifier {
    (void)specifier;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"输入框预览"
                                                                   message:@"保留系统键盘与原生输入。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder=@"示例文字"; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)viewDesktopDiagnostics:(PSSpecifier *)specifier {
    (void)specifier;
    LADesktopReportController *controller=[LADesktopReportController new];
    controller.report=LAReadDesktopReport();
    [self.navigationController pushViewController:controller animated:YES];
}

- (void)resetDefaults:(PSSpecifier *)specifier {
    (void)specifier;
    NSDictionary *defaults = @{
        LA_KEY_ENABLED: @(LA_DEFAULT_ENABLED),
        LA_KEY_DESKTOP_DIAGNOSTICS: @(LA_DEFAULT_DESKTOP_DIAGNOSTICS),
        LA_KEY_SPRING_MOTION: @(LA_DEFAULT_SPRING_MOTION),
        LA_KEY_CAPSULE_BUTTONS: @(LA_DEFAULT_CAPSULE_BUTTONS),
        LA_KEY_CORNER_RADIUS: @(LA_DEFAULT_CORNER_RADIUS),
        LA_KEY_GLASS_TRANSPARENCY: @(LA_DEFAULT_GLASS_TRANSPARENCY),
        LA_KEY_RIM_GLOW: @(LA_DEFAULT_GLASS_GAIN),
        LA_KEY_RIM_SHADE: @(LA_DEFAULT_GLASS_GAIN),
        LA_KEY_CARD_SHADOW: @(LA_DEFAULT_GLASS_GAIN)
    };
    LASaveAndBroadcastPrefs(defaults);
    [self reloadSpecifiers];
}

@end
