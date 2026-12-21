#import "CG27PageController.h"
#import "../../shared/SystemGlassConfiguration.h"

@interface PSListController (I27SystemGlass)
- (void)reloadSpecifiers;
@end

@interface I27SystemGlassPage : CG27PageController
@end

@implementation I27SystemGlassPage

- (void)viewWillDisappear:(BOOL)animated {
    [self.view endEditing:YES];
    (void)I27GSPublishSavedPreference(NULL);
    [super viewWillDisappear:animated];
}

- (void)showHintGS:(NSString *)text {
    UIView *host = self.navigationController.view ?: self.view;
    if (!host) return;
    UILabel *pill = [[UILabel alloc] init];
    pill.text = text;
    pill.textColor = UIColor.whiteColor;
    pill.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.82];
    pill.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    pill.textAlignment = NSTextAlignmentCenter;
    pill.layer.cornerRadius = 16;
    pill.clipsToBounds = YES;
    [pill sizeToFit];
    CGFloat w = MIN(host.bounds.size.width - 40, pill.bounds.size.width + 28);
    pill.frame = CGRectMake((host.bounds.size.width - w) * 0.5,
                            host.bounds.size.height - host.safeAreaInsets.bottom - 76, w, 32);
    pill.alpha = 0;
    [host addSubview:pill];
    [UIView animateWithDuration:0.18 animations:^{ pill.alpha = 1; } completion:^(__unused BOOL f) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.2 animations:^{ pill.alpha = 0; } completion:^(__unused BOOL d) {
                [pill removeFromSuperview];
            }];
        });
    }];
}

- (void)copyLogsGS {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:I27GSDomain];
    NSArray *logs = [d arrayForKey:I27GSDiagnosticLogsKey];
    if (![logs isKindOfClass:NSArray.class] || !logs.count) {
        [self showHintGS:@"暂无诊断日志"];
        return;
    }
    UIPasteboard.generalPasteboard.string = [logs componentsJoinedByString:@"\n"];
    [self showHintGS:[NSString stringWithFormat:@"已复制 %lu 条诊断日志", (unsigned long)logs.count]];
}

- (void)clearLogsGS {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:I27GSDomain];
    [d removeObjectForKey:I27GSDiagnosticLogsKey];
    [d synchronize];
    [self showHintGS:@"诊断日志已清空"];
}

- (void)resetSystemGlass {
    NSArray *keys = @[I27GSSearchKey, I27GSFloatingKey, I27GSLibraryKey, I27GSSpotlightKey,
                      I27GSNavigationKey, I27GSDiagnosticsKey, I27GSExcludeKey, I27GSDiagnosticLogsKey];
    CFPreferencesSetMultiple(NULL, (__bridge CFArrayRef)keys, (__bridge CFStringRef)I27GSDomain,
                             kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesAppSynchronize((__bridge CFStringRef)I27GSDomain);
    NSError *error = nil;
    if (!I27GSPublishSavedPreference(&error))
        NSLog(@"[iOS27SystemGlass] Reset publish failed: %@:%ld", error.domain, (long)error.code);
    [self reloadSpecifiers];
    [self showHintGS:@"已恢复系统全局玻璃默认设置"];
}

@end
