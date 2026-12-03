// MyTweak 设置面板 — 面板标准结构（照 wacljcr/FloatingURL 验证可用结构）
// 关键四点（偏离会崩）：
//   1) import 真实 <Preferences/Preferences.h>，直接继承 PSListController
//   2) - (id)specifiers：仅当 _specifiers 为空时 loadSpecifiersFromPlistName:@"Root"，返回 id
//   3) viewDidLoad 只调 [super viewDidLoad]（不自建 table、不返回空 specifiers）
//   4) Makefile 显式链接 Preferences.framework（chained fixups 下 dynamic_lookup 会被 dyld 拒载）
#import <Preferences/Preferences.h>
#import "MinisDiagnostics.h"

#define TWEAK_NAME    @"MyTweak"
#define TWEAK_VERSION @"1.0.0"

@interface MyTweakRootListController : PSListController
@end

@implementation MyTweakRootListController

- (id)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
}

// Root.plist 的 PSButtonCell action=copyDiagnostics 由此触发
- (void)copyDiagnostics {
    NSString *report = [MinisDiagnostics collectReportForTweak:TWEAK_NAME version:TWEAK_VERSION];
    [UIPasteboard generalPasteboard].string = report;
    [MinisDiagnostics log:@"diagnostics copied to pasteboard"];

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"已复制诊断"
            message:@"诊断报告已复制到剪贴板，可直接粘贴给大模型分析。"
            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
