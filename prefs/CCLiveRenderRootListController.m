#import "CCLiveRenderRootListController.h"
#import <UIKit/UIKit.h>

@implementation CCLiveRenderRootListController

// 明确从本 bundle 找 Root.plist（PreferenceLoader 以 isController 加载时，
// 某些 iOS 版本 bundle 不会自动指向偏好包，导致 specifiers 为空）。
- (NSBundle *)bundle {
    return [NSBundle bundleForClass:[self class]];
}

// 必须写进父类真实的 _specifiers ivar，表格数据源直接读它。
- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

// 「关注插件作者」：优先酷安 App scheme，失败回退网页（Universal Link）。
- (void)followAuthor {
    NSURL *appURL = [NSURL URLWithString:@"coolmarket://u/3537755"];
    NSURL *webURL = [NSURL URLWithString:@"http://www.coolapk.com/u/3537755"];
    UIApplication *app = [UIApplication sharedApplication];
    [app openURL:appURL options:@{} completionHandler:^(BOOL success) {
        if (!success) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [app openURL:webURL options:@{} completionHandler:nil];
            });
        }
    }];
}

@end
