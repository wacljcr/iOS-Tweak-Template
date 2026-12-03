// MyTweak — 点击状态栏时间区域弹出日历浮层
// v1.0.4：状态栏触摸可能不经过 UIWindow sendEvent:（iOS 16 状态栏为系统层），
// 故同时 hook UIApplication sendEvent:（SpringBoard 所有触摸必经），双保险。
// 浮层去重（防 UIApplication/UIWindow 同一触摸触发两次）。
// 构建管线为纯 clang（无 logos.pl），故用运行时 method swizzling。
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import "MinisDiagnostics.h"

// 宏值为 C 字符串（不含 @），调用处用 @PREF_X 生成 NSString
#define PREF_DOMAIN "com.example.MyTweak"
#define PREF_KEY_ENABLED "enabled"

// 前向声明 + 全局浮层窗口（去重）。声明提前，供 SCalOverlayView.dismiss 使用。
@class SCalWindow;
static SCalWindow *scCurrentWin = nil;

// ---------------- 日历浮层视图 ----------------
@interface SCalOverlayView : UIView <UIGestureRecognizerDelegate>
- (instancetype)initWithCenterPoint:(CGPoint)pt;
@end

@interface SCalOverlayView ()
@property (nonatomic, strong) NSDate *displayMonth;
@property (nonatomic, strong) UILabel *monthLabel;
@property (nonatomic, strong) UIButton *prevBtn, *nextBtn, *todayBtn;
@property (nonatomic, strong) NSMutableArray<UIButton *> *dayButtons;
@property (nonatomic, strong) NSDate *today;
@property (nonatomic, weak) UIWindow *ownerWindow;
@end

@implementation SCalOverlayView

- (NSCalendar *)cal {
    NSCalendar *c = [NSCalendar currentCalendar];
    c.firstWeekday = 1; // 周日开头
    return c;
}

- (instancetype)initWithCenterPoint:(CGPoint)pt {
    CGFloat w = 300, h = 330;
    self = [super initWithFrame:CGRectMake(0, 0, w, h)];
    if (self) {
        self.layer.cornerRadius = 16;
        self.clipsToBounds = YES;
        self.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return tc.userInterfaceStyle == UIUserInterfaceStyleDark
                ? [UIColor colorWithRed:0.11 green:0.11 blue:0.13 alpha:1.0]
                : [UIColor whiteColor];
        }];

        self.today = [NSDate date];
        self.displayMonth = self.today;

        self.monthLabel = [UILabel new];
        self.monthLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        self.monthLabel.textAlignment = NSTextAlignmentCenter;
        self.monthLabel.frame = CGRectMake(40, 12, w-80, 26);
        [self addSubview:self.monthLabel];

        self.prevBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [self.prevBtn setTitle:@"‹" forState:UIControlStateNormal];
        self.prevBtn.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightMedium];
        self.prevBtn.frame = CGRectMake(6, 8, 34, 34);
        [self.prevBtn addTarget:self action:@selector(prevMonth) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:self.prevBtn];

        self.nextBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [self.nextBtn setTitle:@"›" forState:UIControlStateNormal];
        self.nextBtn.titleLabel.font = [UIFont systemFontOfSize:24 weight:UIFontWeightMedium];
        self.nextBtn.frame = CGRectMake(w-40, 8, 34, 34);
        [self.nextBtn addTarget:self action:@selector(nextMonth) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:self.nextBtn];

        self.todayBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [self.todayBtn setTitle:@"今天" forState:UIControlStateNormal];
        self.todayBtn.titleLabel.font = [UIFont systemFontOfSize:13];
        self.todayBtn.frame = CGRectMake(w/2.0-30, 12, 60, 26);
        [self.todayBtn addTarget:self action:@selector(goToday) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:self.todayBtn];

        NSArray *wks = @[@"日", @"一", @"二", @"三", @"四", @"五", @"六"];
        for (int i = 0; i < 7; i++) {
            UILabel *l = [UILabel new];
            l.text = wks[i];
            l.font = [UIFont systemFontOfSize:12];
            l.textAlignment = NSTextAlignmentCenter;
            l.frame = CGRectMake(i*(w/7.0), 44, w/7.0, 18);
            l.textColor = [UIColor secondaryLabelColor];
            [self addSubview:l];
        }

        self.dayButtons = [NSMutableArray array];
        for (int i = 0; i < 42; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.titleLabel.font = [UIFont systemFontOfSize:15];
            b.layer.cornerRadius = 16;
            b.frame = CGRectMake((i%7)*(w/7.0), (i/7)*44 + 4, w/7.0, 40);
            [self addSubview:b];
            [self.dayButtons addObject:b];
        }
        [self refreshForDate:self.displayMonth];
    }
    return self;
}

- (NSDateComponents *)offsetMonth:(NSInteger)m {
    NSDateComponents *d = [NSDateComponents new];
    d.month = m;
    return d;
}

- (void)refreshForDate:(NSDate *)date {
    NSCalendar *cal = [self cal];
    NSDateComponents *mc = [cal components:NSCalendarUnitYear|NSCalendarUnitMonth fromDate:date];
    self.displayMonth = [cal dateFromComponents:mc];

    static NSDateFormatter *fmt;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ fmt = [NSDateFormatter new]; });
    fmt.dateFormat = @"yyyy年 M月";
    self.monthLabel.text = [fmt stringFromDate:self.displayMonth];

    NSRange days = [cal rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:self.displayMonth];
    NSInteger numOfDays = days.length;
    NSDateComponents *first = [cal components:NSCalendarUnitWeekday fromDate:self.displayMonth];
    NSInteger firstWeekdayIdx = first.weekday - 1;

    NSDateComponents *tc = [cal components:NSCalendarUnitYear|NSCalendarUnitMonth|NSCalendarUnitDay fromDate:self.today];

    for (int i = 0; i < 42; i++) {
        UIButton *b = self.dayButtons[i];
        NSInteger dayNum = i - (NSInteger)firstWeekdayIdx + 1;
        if (dayNum >= 1 && dayNum <= numOfDays) {
            [b setTitle:[NSString stringWithFormat:@"%ld", (long)dayNum] forState:UIControlStateNormal];
            b.hidden = NO;
            b.userInteractionEnabled = NO;
            BOOL isToday = (tc.year == mc.year && tc.month == mc.month && tc.day == dayNum);
            if (isToday) {
                b.backgroundColor = [UIColor systemBlueColor];
                [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
                b.titleLabel.font = [UIFont boldSystemFontOfSize:15];
            } else {
                b.backgroundColor = [UIColor clearColor];
                [b setTitleColor:[UIColor labelColor] forState:UIControlStateNormal];
                b.titleLabel.font = [UIFont systemFontOfSize:15];
            }
        } else {
            [b setTitle:@"" forState:UIControlStateNormal];
            b.backgroundColor = [UIColor clearColor];
            b.hidden = YES;
        }
    }
}

- (void)prevMonth {
    self.displayMonth = [[self cal] dateByAddingComponents:[self offsetMonth:-1]
                                                 toDate:self.displayMonth options:0];
    [self refreshForDate:self.displayMonth];
}
- (void)nextMonth {
    self.displayMonth = [[self cal] dateByAddingComponents:[self offsetMonth:1]
                                                 toDate:self.displayMonth options:0];
    [self refreshForDate:self.displayMonth];
}
- (void)goToday {
    self.displayMonth = self.today;
    [self refreshForDate:self.displayMonth];
}
- (void)dismiss {
    UIWindow *w = self.ownerWindow;
    [UIView animateWithDuration:0.15 animations:^{ w.alpha = 0; }
                     completion:^(BOOL done){ [w setHidden:YES]; [w removeFromSuperview]; scCurrentWin = nil; }];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch {
    return ![self pointInside:[touch locationInView:self] withEvent:nil];
}
@end

// ---------------- 浮层容器窗口 ----------------
@interface SCalWindow : UIWindow
@end
@implementation SCalWindow
@end

// ---------------- 偏好 ----------------
static BOOL scEnabled = YES;

static void scLoadPrefs(void) {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@PREF_DOMAIN];
    if ([d objectForKey:@PREF_KEY_ENABLED] != nil) {
        scEnabled = [d boolForKey:@PREF_KEY_ENABLED];
    } else {
        scEnabled = YES;
    }
}

// ---------------- 弹出日历 ----------------
static void scShowCalendarAtPoint(CGPoint pt) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (scCurrentWin) return;   // 已显示，去重

        UIWindowScene *scene = nil;
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if (s.activationState == UISceneActivationStateForegroundActive &&
                [s isKindOfClass:[UIWindowScene class]]) { scene = (UIWindowScene *)s; break; }
        }
        if (!scene) { [MinisDiagnostics log:@"no active scene"]; return; }

        SCalWindow *win = [[SCalWindow alloc] initWithWindowScene:scene];
        win.windowLevel = UIWindowLevelStatusBar + 100;
        win.frame = scene.coordinateSpace.bounds;
        win.backgroundColor = [UIColor colorWithWhite:0 alpha:0.25];
        win.userInteractionEnabled = YES;

        SCalOverlayView *ov = [[SCalOverlayView alloc] initWithCenterPoint:pt];
        ov.ownerWindow = win;
        ov.translatesAutoresizingMaskIntoConstraints = NO;
        [win addSubview:ov];
        [NSLayoutConstraint activateConstraints:@[
            [ov.topAnchor constraintEqualToAnchor:win.topAnchor constant:60],
            [ov.centerXAnchor constraintEqualToAnchor:win.centerXAnchor],
            [ov.widthAnchor constraintEqualToConstant:300],
            [ov.heightAnchor constraintEqualToConstant:330],
        ]];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
            initWithTarget:ov action:@selector(dismiss)];
        tap.delegate = (id<UIGestureRecognizerDelegate>)ov;
        [win addGestureRecognizer:tap];

        scCurrentWin = win;
        win.hidden = NO;
        win.alpha = 0;
        [win makeKeyAndVisible];
        [UIView animateWithDuration:0.18 animations:^{ win.alpha = 1; }];
        [MinisDiagnostics log:@"calendar shown"];
    });
}

// 判断触摸点是否落在状态栏时间区域（左侧，避开电池/信号）
static BOOL scIsTimeAreaTap(CGPoint loc, UIWindow *win) {
    CGFloat sbH = win.windowScene.statusBarManager.statusBarFrame.size.height;
    if (sbH <= 0) sbH = 47;
    CGFloat w = win.bounds.size.width;
    return (loc.y <= sbH + 6) && (loc.x >= 40) && (loc.x <= w * 0.38);
}

// ---------------- Swizzle UIApplication sendEvent:（上层，所有触摸必经）----------------
static void (*orig_app_sendEvent)(id, SEL, UIEvent *);

static void sc_app_sendEvent(id self, SEL _cmd, UIEvent *event) {
    scLoadPrefs();   // 每次事件现读偏好（避开跨进程通知/CF 链接依赖）
    @try {
        if (scEnabled && !scCurrentWin && event.type == UIEventTypeTouches) {
            UITouch *t = [event allTouches].anyObject;
            if (t && t.phase == UITouchPhaseBegan) {
                UIWindow *win = t.window;
                if (win && ![win isKindOfClass:[SCalWindow class]]) {
                    CGPoint loc = [t locationInView:win];
                    if (scIsTimeAreaTap(loc, win)) {
                        scShowCalendarAtPoint(loc);
                    }
                }
            }
        }
    } @catch (NSException *e) {
        [MinisDiagnostics log:@"app sendEvent err: %@", e.description];
    }
    orig_app_sendEvent(self, _cmd, event);
}

// ---------------- Swizzle UIWindow sendEvent:（兜底）----------------
static void (*orig_sendEvent)(id, SEL, UIEvent *);

static void sc_sendEvent(id self, SEL _cmd, UIEvent *event) {
    scLoadPrefs();   // 每次事件现读偏好
    @try {
        if (scEnabled && !scCurrentWin && event.type == UIEventTypeTouches) {
            UITouch *t = [event allTouches].anyObject;
            if (t && t.phase == UITouchPhaseBegan) {
                UIWindow *win = (UIWindow *)self;
                if ([win isKindOfClass:[SCalWindow class]]) {
                    orig_sendEvent(self, _cmd, event);
                    return;
                }
                CGPoint loc = [t locationInView:win];
                if (scIsTimeAreaTap(loc, win)) {
                    scShowCalendarAtPoint(loc);
                }
            }
        }
    } @catch (NSException *e) {
        [MinisDiagnostics log:@"sendEvent err: %@", e.description];
    }
    orig_sendEvent(self, _cmd, event);
}

__attribute__((constructor)) static void scInit(void) {
    @autoreleasepool {
        scLoadPrefs();

        // UIApplication sendEvent:（上层）
        Method am = class_getInstanceMethod([UIApplication class], @selector(sendEvent:));
        if (am) {
            orig_app_sendEvent = (void (*)(id, SEL, UIEvent *))method_getImplementation(am);
            method_setImplementation(am, (IMP)sc_app_sendEvent);
        }
        // UIWindow sendEvent:（兜底）
        Method m = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
        if (m) {
            orig_sendEvent = (void (*)(id, SEL, UIEvent *))method_getImplementation(m);
            method_setImplementation(m, (IMP)sc_sendEvent);
        }
        [MinisDiagnostics log:@"MyTweak loaded, enabled=%d", scEnabled];
    }
}
