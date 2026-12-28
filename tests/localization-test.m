// Run in a temporary bundle with the real translations and no live status item.
#import "Session/AwakeSession.h"
#import "Settings/AccessibilityGuide.h"
#import "status-menu-fixture.h"

#import "Settings/Settings.m"

@interface FrenchSettings : OcculterSettings
@end
@implementation FrenchSettings
- (void)checkLayout {
    [self buildPopover];
    NSView *pane=popover.contentViewController.view;
    NSWindow *window=[[NSWindow alloc] initWithContentRect:pane.bounds styleMask:NSWindowStyleMaskBorderless
        backing:NSBackingStoreBuffered defer:NO];
    window.contentView=pane;
    pane.frameSize=popover.contentSize;
    [pane layoutSubtreeIfNeeded];
    assert([authenticate.itemArray[1].title isEqual:@"Après une absence"]);
    for (NSView *view in pane.subviews) {
        if ([view isKindOfClass:NSStackView.class]) {
            assert(NSMaxX(view.frame)<NSMinX(cliSwitch.frame));
            assert([(NSStackView *)view arrangedSubviews].count==2);
        }
        if ([view isKindOfClass:NSTextField.class] && !view.hidden)
            assert(view.intrinsicContentSize.width<=NSWidth(view.frame));
    }
}
@end

static void checkTables(void) {
    NSBundle *bundle=NSBundle.mainBundle;
    for (NSString *table in @[@"Localizable",@"InfoPlist",@"AppShortcuts"]) {
        NSDictionary *(^strings)(NSString *)=^(NSString *language) {
            NSString *path=[bundle pathForResource:table ofType:@"strings" inDirectory:nil forLocalization:language];
            return [NSDictionary dictionaryWithContentsOfFile:path];
        };
        NSDictionary *en=strings(@"en"), *fr=strings(@"fr");
        assert(en.count && [[NSSet setWithArray:en.allKeys] isEqual:[NSSet setWithArray:fr.allKeys]]);
        NSRegularExpression *token=[NSRegularExpression regularExpressionWithPattern:@"%ld|%@|[$][{][^}]+[}]" options:0 error:nil];
        for (NSString *key in en) {
            assert([fr[key] length]);
            NSArray *(^tokens)(NSString *)=^(NSString *value) {
                NSMutableArray *result=[NSMutableArray array];
                for (NSTextCheckingResult *match in [token matchesInString:value options:0 range:NSMakeRange(0,value.length)])
                    [result addObject:[value substringWithRange:match.range]];
                return [result copy];
            };
            assert([tokens(en[key]) isEqual:tokens(fr[key])]);
        }
    }
}

int main(void) { @autoreleasepool {
    [OcculterApplication sharedApplication];
    checkTables();
    [[FrenchSettings new] checkLayout];
    AwakeSession *session=[AwakeSession new];
    StatusMenu *status=[[StatusMenu alloc] initWithItem:nil session:session delegate:nil];
    NSMenu *menu=status.menu;
    NSMenuItem *awake=[menu itemWithTitle:@"Rester éveillé"];
    NSMenu *hide=[menu itemWithTitle:@"Masquage automatique"].submenu;
    assert([[hide itemWithTag:HideWalkingAway].title isEqual:@"À mon départ"]);
    assert([[hide itemWithTag:5].title isEqual:@"5 min"]);
    assert([[awake.submenu itemWithTag:60].title isEqual:@"1 h"]);
    assert([menuCountdownText(23*3600+59*60) isEqual:@"23 h 59 min"]);
    assert([countdownText(23*3600+59*60) isEqual:@"23h 59m"]);
    NSFont *font=[NSFont menuFontOfSize:0];
    CGFloat title=[awake.title sizeWithAttributes:@{NSFontAttributeName:font}].width;
    CGFloat timer=[menuCountdownText(86340) sizeWithAttributes:@{NSFontAttributeName:font}].width;
    assert(menu.minimumWidth>=title+timer+menuLayout().markedInset+menuLayout().trailingInset+13);
    UntilRow *until=(id)[awake.submenu itemWithTitle:@"Jusqu’à"].view;
    assert(until && NSMaxX(until.titleLabel.frame)<NSMinX(until.timeRect));
    AccessibilityGuide *guide=[[AccessibilityGuide alloc] initWithTarget:nil cancel:NULL];
    for (NSTextField *label in guide.contentView.subviews) {
        if (![label isKindOfClass:NSTextField.class]) continue;
        NSSize size=[label.cell cellSizeForBounds:NSMakeRect(0,0,NSWidth(label.frame),CGFLOAT_MAX)];
        assert(size.height<=NSHeight(label.frame));
    }
    puts("French menu, timer, accessibility guide and translation tables passed");
}}
