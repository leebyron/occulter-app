// Run in a temporary bundle with the real translations and no live status item.
#import "Session/AwakeSession.h"
#import "Settings/AccessibilityGuide.h"
#import "status-menu-fixture.h"

#import "Settings/Settings.m"

@interface LocalizedSettings : OcculterSettings
@end
@implementation LocalizedSettings
- (void)checkLayout:(NSDictionary *)strings {
    [self buildPopover];
    NSView *pane=popover.contentViewController.view;
    NSWindow *window=[[NSWindow alloc] initWithContentRect:pane.bounds styleMask:NSWindowStyleMaskBorderless
        backing:NSBackingStoreBuffered defer:NO];
    window.contentView=pane;
    pane.frameSize=popover.contentSize;
    [pane layoutSubtreeIfNeeded];
    assert([authenticate.itemArray[1].title isEqual:strings[@"After Being Away"]]);
    assert([authenticate.itemArray[2].title isEqual:strings[@"While Away"]]);
    for (NSView *view in pane.subviews) {
        if ([view isKindOfClass:NSStackView.class]) {
            assert(NSMaxX(view.frame)<NSMinX(cliSwitch.frame));
            // The command pill can have text before it, after it or both.
            NSArray<NSString *> *parts=[strings[@"Install %@ CLI"] componentsSeparatedByString:@"%@"];
            assert(parts.count==2);
            assert([(NSStackView *)view arrangedSubviews].count==1+(parts[0].length>0)+(parts[1].length>0));
        }
        if ([view isKindOfClass:NSTextField.class] && !view.hidden)
            assert(view.intrinsicContentSize.width<=NSWidth(view.frame));
    }
}
@end

static NSDictionary *checkTables(NSString *language) {
    NSDictionary *labels=nil;
    NSBundle *bundle=NSBundle.mainBundle;
    for (NSString *table in @[@"Localizable",@"InfoPlist",@"AppShortcuts"]) {
        NSDictionary *(^strings)(NSString *)=^(NSString *code) {
            NSString *directory=[code stringByAppendingPathExtension:@"lproj"];
            NSString *path=[bundle.resourcePath stringByAppendingPathComponent:directory];
            path=[path stringByAppendingPathComponent:[table stringByAppendingPathExtension:@"strings"]];
            return [NSDictionary dictionaryWithContentsOfFile:path];
        };
        NSDictionary *en=strings(@"en"), *translated=strings(language);
        if ([table isEqual:@"Localizable"]) labels=translated;
        assert(en.count && [[NSSet setWithArray:en.allKeys] isEqual:[NSSet setWithArray:translated.allKeys]]);
        NSRegularExpression *token=[NSRegularExpression regularExpressionWithPattern:@"%ld|%@|[$][{][^}]+[}]" options:0 error:nil];
        for (NSString *key in en) {
            assert([translated[key] length]);
            NSArray *(^tokens)(NSString *)=^(NSString *value) {
                NSMutableArray *result=[NSMutableArray array];
                for (NSTextCheckingResult *match in [token matchesInString:value options:0 range:NSMakeRange(0,value.length)])
                    [result addObject:[value substringWithRange:match.range]];
                return [result copy];
            };
            assert([tokens(en[key]) isEqual:tokens(translated[key])]);
        }
    }
    return labels;
}

int main(void) { @autoreleasepool {
    [OcculterApplication sharedApplication];
    NSString *language=[NSUserDefaults.standardUserDefaults stringForKey:@"TestLanguage"];
    assert([NSBundle.mainBundle.preferredLocalizations.firstObject isEqual:language]);
    NSDictionary *strings=checkTables(language);
    [[LocalizedSettings new] checkLayout:strings];
    AwakeSession *session=[AwakeSession new];
    StatusMenu *status=[[StatusMenu alloc] initWithItem:nil session:session delegate:nil];
    NSMenu *menu=status.menu;
    NSMenuItem *awake=[menu itemWithTitle:strings[@"Stay Awake"]];
    NSMenu *hide=[menu itemWithTitle:strings[@"Hide Screen After"]].submenu;
    NSDictionary *walking=@{@"fr":@"À mon départ",@"es":@"Al alejarme",@"de":@"Beim Weggehen"};
    assert([[hide itemWithTag:HideWalkingAway].title isEqual:walking[language]]);
    assert([[hide itemWithTag:5].title isEqual:@"5 min"]);
    assert([[awake.submenu itemWithTag:60].title isEqual:@"1 h"]);
    assert([menuCountdownText(23*3600+59*60) isEqual:@"23 h 59 min"]);
    assert([countdownText(23*3600+59*60) isEqual:@"23h 59m"]);
    NSFont *font=[NSFont menuFontOfSize:0];
    CGFloat title=[awake.title sizeWithAttributes:@{NSFontAttributeName:font}].width;
    CGFloat timer=[menuCountdownText(86340) sizeWithAttributes:@{NSFontAttributeName:font}].width;
    assert(menu.minimumWidth>=title+timer+menuLayout().markedInset+menuLayout().countdownInset);
    UntilRow *until=(id)[awake.submenu itemWithTitle:strings[@"Until"]].view;
    assert(until && NSMaxX(until.titleLabel.frame)<NSMinX(until.timeRect));
    AccessibilityGuide *guide=[[AccessibilityGuide alloc] initWithTarget:nil cancel:NULL];
    for (NSTextField *label in guide.contentView.subviews) {
        if (![label isKindOfClass:NSTextField.class]) continue;
        NSSize size=[label.cell cellSizeForBounds:NSMakeRect(0,0,NSWidth(label.frame),CGFLOAT_MAX)];
        assert(size.height<=NSHeight(label.frame));
    }
    printf("%s menu, settings, timer, accessibility guide and translation tables passed\n",language.UTF8String);
}}
