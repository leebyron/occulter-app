#import "input-fixture.h"
#define main appmain
#include "Occulter.m"
#undef main
#import "awake-fixture.h"
#import "status-menu-fixture.h"
@interface FakePower:NSObject
@property BOOL enabled;
@end
@implementation FakePower
@end
@interface DurationTest:AppDelegate
@end
@implementation DurationTest
- (void)schedule {}
- (void)run {
    power=(id)[FakePower new];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"IdleMinutes"];
    statusMenu=[[StatusMenu alloc] initWithItem:nil session:awakeSession delegate:self];
    NSMenu *menu=statusMenu.menu;
    NSMenuItem *keepAwake=menu.itemArray.firstObject;
    NSMenuItem *automatic=[menu itemWithTitle:@"Hide Screen After"];
    NSMenuItem *settingsItem=[menu itemWithTitle:@"Settings…"];
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs removeObjectForKey:@"StayAwakeOnLaunch"];
    assert([countdownText(3*3600+21*60) isEqual:@"3h 21m"]);
    assert([countdownText(3600) isEqual:@"1h"]);
    assert([countdownText(1799.1) isEqual:@"30m"]);
    assert([countdownText(901) isEqual:@"16m"]);
    assert([countdownText(900) isEqual:@"15:00"]);
    assert([countdownText(754) isEqual:@"12:34"]);
    assert([countdownText(.1) isEqual:@"0:01"]);
    [prefs setBool:YES forKey:@"KeepMacAwake"];
    [awakeSession load];
    assert(!power.enabled && ![prefs boolForKey:@"StayAwakeOnLaunch"]);
    [awakeSession select:-1];
    [awakeSession load];
    assert(!power.enabled);
    [prefs setBool:YES forKey:@"StayAwakeOnLaunch"];
    [awakeSession load];
    assert(power.enabled && awakeSession.choice==-1);
    assert(menu.itemArray.firstObject==keepAwake);
    NSArray *titles=@[@"Always",@"5m",@"15m",@"30m",@"1h",@"6h",@"Until",@"Off"];
    assert([[keepAwake.submenu.itemArray valueForKey:@"title"] isEqual:titles]);
    NSArray *delays=@[@(HideWalkingAway),@1,@5,@10,@30,@0];
    assert([[automatic.submenu.itemArray valueForKey:@"tag"] isEqual:delays]);
    assert([automatic.submenu.itemArray.lastObject.title isEqual:@"Off"]);
    NSMenuItem *about=[menu itemWithTitle:@"About Occulter…"];
    assert(about && [menu indexOfItem:about]+1==[menu indexOfItem:settingsItem]);
    assert(about.target==self && about.action==@selector(showAbout:) && !about.keyEquivalent.length);
    ShortcutRow *row=(ShortcutRow *)about.view;
    assert([row.label isEqual:about.title] && [row isMemberOfClass:[menu itemWithTitle:@"Hide Screen"].view.class]);
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    assert([row.keys isEqual:(version.length ? [@"v" stringByAppendingString:version] : @"")]);
    // Ventura screenshot geometry, including a reserved state column.
    MenuLayout compact=measuredMenuLayout(NSMakeSize(200,32),NSMakeSize(200,32),NSMakeSize(200,54));
    assert(compact.height==22 && compact.firstCenter==16 && compact.compact);
    assert(compact.markedInset==24 && compact.plainInset==24 && compact.trailingInset==13);
    MenuLayout modern=measuredMenuLayout(NSMakeSize(211,34),NSMakeSize(224,34),NSMakeSize(224,58));
    assert(modern.height==24 && modern.firstCenter==17 && !modern.compact);
    assert(modern.markedInset==30 && modern.plainInset==16 && modern.trailingInset==18);
    assert(compact.countdownInset==33 && modern.countdownInset==33);
    [row viewWillDraw];
    assert(NSHeight(row.frame)==menuLayout().height);
    assert(NSMinX(row.titleLabel.frame)==menuTitleLabelX(menu,row,NO));
    assert(NSMaxX(row.detailLabel.frame)-2==NSWidth(row.bounds)-menuLayout().trailingInset);
    assert([row.detailLabel.textColor isEqual:menuDetailColor()]);
    assert(!automatic.submenu.autoenablesItems);
    for (NSNumber *n in @[@(-1),@5,@15,@30,@60,@360,@0]) {
        NSInteger duration=n.integerValue;
        NSMenuItem *choice=[keepAwake.submenu itemWithTag:duration];
        assert(choice);
        chooseMenuItem(choice);
        assert(keepAwake.state==(duration!=0));
        assert(automatic.enabled==(duration<0 || duration>1));
        assert([keepAwake.title isEqual:@"Stay Awake"]);
        if (duration>0) {
            assert([statusMenu.countdown.stringValue containsString:@":"]==(duration<=15));
            [statusMenu menuWillOpen:menu];
            assert(statusMenu.countdownTimer.valid);
            assert(keepAwake.submenu.delegate==statusMenu);
            [statusMenu menu:menu willHighlightItem:keepAwake];
            assert([statusMenu.countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [statusMenu menuWillOpen:keepAwake.submenu];
            [statusMenu updateCountdown];
            assert([statusMenu.countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [statusMenu menu:keepAwake.submenu willHighlightItem:nil];
            assert([statusMenu.countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [statusMenu menu:keepAwake.submenu willHighlightItem:choice];
            [statusMenu updateCountdown];
            assert([statusMenu.countdown.textColor isEqual:menuDetailColor()]);
            // Moving into empty space clears the child highlight, but the
            // parent row still has the subdued appearance of an open submenu.
            [statusMenu menu:keepAwake.submenu willHighlightItem:nil];
            assert([statusMenu.countdown.textColor isEqual:menuDetailColor()]);
            [statusMenu updateCountdown];
            assert([statusMenu.countdown.textColor isEqual:menuDetailColor()]);
            NSRect bounds=NSMakeRect(0,0,228,176);
            statusMenu.countdown.frame=NSMakeRect(127,9,70,16);
            [statusMenu trackCountdownPointer:NSMakePoint(70,17) inBounds:bounds];
            assert([statusMenu.countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [statusMenu trackCountdownPointer:NSMakePoint(250,17) inBounds:bounds];
            assert([statusMenu.countdown.textColor isEqual:menuDetailColor()]);
            [statusMenu menu:menu willHighlightItem:keepAwake];
            assert([statusMenu.countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [statusMenu menu:keepAwake.submenu willHighlightItem:choice];
            [statusMenu menuDidClose:keepAwake.submenu];
            assert([statusMenu.countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [statusMenu menu:menu willHighlightItem:automatic];
            assert([statusMenu.countdown.textColor isEqual:menuDetailColor()]);
            [statusMenu menuDidClose:menu];
            assert(!statusMenu.countdownTimer);
        } else assert(!statusMenu.countdown.superview && !statusMenu.countdown.stringValue.length);
        assert(choice.state && power.enabled==(duration!=0));
        assert((awakeSession.timer!=nil)==(duration>0));
        if (duration>0) assert(fabs(awakeSession.deadline.timeIntervalSinceNow-duration*60)<1);
        for (NSMenuItem *entry in automatic.submenu.itemArray) {
            assert(entry.enabled==((duration<0 || duration>1) && (entry.tag==0 || duration<0 || entry.tag<duration)));
        }
    }
    chooseMenuItem([keepAwake.submenu itemWithTag:-1]);
    chooseMenuItem([automatic.submenu itemWithTag:30]);
    assert(awakeSession.idleMinutes==30 && automatic.state && [automatic.title isEqual:@"Hide Screen After"]);
    chooseMenuItem([keepAwake.submenu itemWithTag:30]);
    assert(!awakeSession.idleMinutes && !automatic.state && [automatic.title isEqual:@"Hide Screen After"]);
    chooseMenuItem([automatic.submenu itemWithTag:30]);
    assert(!awakeSession.idleMinutes && !automatic.state && [automatic.title isEqual:@"Hide Screen After"]);
    chooseMenuItem([keepAwake.submenu itemWithTag:60]);
    assert(awakeSession.idleMinutes==30 && automatic.state && [automatic.submenu itemWithTag:30].state);
    chooseMenuItem([keepAwake.submenu itemWithTag:0]);
    assert(!awakeSession.idleMinutes && !automatic.enabled);
    input.activity=0;
    [awakeSession load];
    assert(awakeSession.choice==-1 && awakeSession.idleMinutes==30 && now()-input.activity<1);
    chooseMenuItem([keepAwake.submenu itemWithTag:5]);
    assert(!awakeSession.idleMinutes && automatic.enabled);
    chooseMenuItem([automatic.submenu itemWithTag:0]);
    chooseMenuItem([keepAwake.submenu itemWithTag:30]);
    chooseMenuItem([keepAwake.submenu itemWithTag:-1]);
    assert(!awakeSession.idleMinutes && !automatic.state);
    chooseMenuItem([keepAwake.submenu itemWithTag:30]);
    chooseMenuItem([automatic.submenu itemWithTag:10]);
    assert(awakeSession.idleMinutes==10);
    // 22 minutes into a 30-minute session, a new 10-minute delay is still valid.
    [awakeSession apply:30 until:[NSDate dateWithTimeIntervalSinceNow:8*60] originalSeconds:0];
    assert([automatic.submenu itemWithTag:10].enabled && ![automatic.submenu itemWithTag:30].enabled);
    chooseMenuItem([automatic.submenu itemWithTag:0]);
    chooseMenuItem([automatic.submenu itemWithTag:10]);
    assert(awakeSession.idleMinutes==10 && [automatic.submenu itemWithTag:10].state);
    [awakeSession suspendAutomaticHide]; // Clear the live delay, keeping the preference.
    NSTimer *old=awakeSession.timer;
    NSDate *end=awakeSession.deadline;
    [awakeSession load];
    assert(awakeSession.idleMinutes==10 && [end isEqual:awakeSession.deadline] && !old.valid);
    [awakeSession expire:old];
    assert(power.enabled);
    [awakeSession apply:5 until:[NSDate dateWithTimeIntervalSinceNow:65] originalSeconds:0];
    [statusMenu menuWillOpen:menu];
    assert([statusMenu.countdown.stringValue hasSuffix:@"1:05"]);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]];
    assert([statusMenu.countdown.stringValue hasSuffix:@"1:04"]);
    [statusMenu menuDidClose:menu];
    [awakeSession apply:5 until:[NSDate dateWithTimeIntervalSinceNow:60.5] originalSeconds:0];
    [statusMenu menuWillOpen:menu];
    assert(automatic.enabled && [automatic.submenu itemWithTag:1].enabled);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.1]];
    [self refresh];
    assert(automatic.enabled && [automatic.submenu itemWithTag:1].enabled && power.enabled);
    [statusMenu menuDidClose:menu];
    [awakeSession apply:10 until:[NSDate dateWithTimeIntervalSinceNow:.12] originalSeconds:0];
    assert(!awakeSession.idleMinutes && power.enabled);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.3]];
    assert(!power.enabled && !awakeSession.timer && !awakeSession.choice && !awakeSession.deadline);
    assert(!automatic.enabled);
    [awakeSession load];
    assert(power.enabled && awakeSession.choice==-1);
    [awakeSession apply:5 until:[NSDate dateWithTimeIntervalSinceNow:300] originalSeconds:0];
    [prefs setBool:NO forKey:@"StayAwakeOnLaunch"];
    assert(power.enabled && awakeSession.timer.valid);
    [awakeSession load];
    assert(!power.enabled && !awakeSession.timer);
    chooseMenuItem([keepAwake.submenu itemWithTag:60]);
    assert(awakeSession.idleMinutes==10 && automatic.state);
    chooseMenuItem([automatic.submenu itemWithTag:0]);
    [awakeSession apply:60 until:[NSDate distantPast] originalSeconds:0];
    assert(!power.enabled);
    chooseMenuItem([keepAwake.submenu itemWithTag:30]);
    chooseMenuItem([automatic.submenu itemWithTag:5]);
    [statusMenu toggleParent:automatic]; assert(!awakeSession.idleMinutes);
    [statusMenu toggleParent:automatic]; assert(awakeSession.idleMinutes==5);
    [statusMenu toggleParent:keepAwake]; assert(!awakeSession.choice && !awakeSession.idleMinutes);
    [statusMenu toggleParent:keepAwake]; assert(awakeSession.choice==30 && awakeSession.idleMinutes==5);
    chooseMenuItem([keepAwake.submenu itemWithTag:0]);
    [statusMenu toggleParent:keepAwake]; assert(awakeSession.choice==-1 && awakeSession.idleMinutes==5);
    // A saved 10-minute session still resumes without a menu preset.
    [statusMenu toggleParent:keepAwake];
    [prefs setInteger:10 forKey:@"LastAwakeMinutes"];
    [statusMenu toggleParent:keepAwake];
    assert(awakeSession.choice==10);
    input.activity=now()-12;
    [self setPause:PauseLock active:YES];
    assert(!awakeSession.timer && !power.enabled && (flow.pauses!=0));
    [self setPause:PauseSleep active:YES];
    [self setPause:PauseDisplays active:YES];
    [self setPause:PauseSaver active:YES];
    [self setPause:PauseSession active:YES];
    input.activity=0;
    [input tick];
    [self setPause:PauseSleep active:NO];
    [self setPause:PauseLock active:NO];
    [self setPause:PauseDisplays active:NO];
    [self setPause:PauseSession active:NO];
    assert((flow.pauses!=0) && !power.enabled && !awakeSession.timer);
    [self setPause:PauseSaver active:NO];
    assert(!(flow.pauses!=0) && power.enabled && awakeSession.timer.valid && awakeSession.deadline.timeIntervalSinceNow>599);
    assert(fabs(now()-input.activity-12)<.2);
    assert(countdownTilt(closeDuration)==0 && countdownTilt(closeDuration/2)>.06);
    // Custom automation durations and menu selections share one session.
    assert((![self handleCommand:@[@"awake",@"45m"]][@"error"]));
    assert(keepAwake.state && ![keepAwake.submenu itemWithTag:45]);
    [statusMenu toggleParent:keepAwake];
    assert(![[self handleCommand:@[@"status"]][@"awake"] boolValue]);
    [statusMenu toggleParent:keepAwake];
    assert([[self handleCommand:@[@"status"]][@"secondsRemaining"] integerValue]==2700);
    chooseMenuItem([keepAwake.submenu itemWithTag:15]);
    assert((![self handleCommand:@[@"extend",@"15m"]][@"error"]));
    assert([keepAwake.submenu itemWithTag:30].state);
    [self handleCommand:@[@"stop"]];
    assert(!keepAwake.state && !power.enabled);
}
@end
int main(){@autoreleasepool{
    [NSApplication sharedApplication];
    [[DurationTest new] run];
    puts("Duration choices, disabled rows, deadline recovery, cancellation and expiration passed");
}}
