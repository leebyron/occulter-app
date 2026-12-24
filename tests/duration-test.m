#define main appmain
#include "Occulter.m"
#undef main
#import "awake-fixture.h"
#include <assert.h>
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
    NSMenu *menu=[self makeStatusMenu];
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
    NSArray *delays=@[@1,@5,@10,@30,@0];
    assert([[automatic.submenu.itemArray valueForKey:@"tag"] isEqual:delays]);
    assert([automatic.submenu.itemArray.lastObject.title isEqual:@"Off"]);
    NSMenuItem *about=[menu itemWithTitle:@"About Occulter…"];
    assert(about && [menu indexOfItem:about]+1==[menu indexOfItem:settingsItem]);
    assert(about.target==self && about.action==@selector(showAbout:) && !about.keyEquivalent.length);
    ShortcutRow *row=(ShortcutRow *)about.view;
    assert([row.label isEqual:about.title] && [row isMemberOfClass:shortcutRow.class]);
    NSString *version=[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    assert([row.keys isEqual:(version.length ? [@"v" stringByAppendingString:version] : @"")]);
    assert(!automatic.submenu.autoenablesItems);
    for (NSNumber *n in @[@(-1),@5,@15,@30,@60,@360,@0]) {
        NSInteger duration=n.integerValue;
        NSMenuItem *choice=[keepAwake.submenu itemWithTag:duration];
        assert(choice);
        [self selectAwake:choice];
        assert(keepAwake.state==(duration!=0));
        assert(automatic.enabled==(duration<0 || duration>1));
        assert([keepAwake.title isEqual:@"Stay Awake"]);
        if (duration>0) {
            assert([countdown.stringValue containsString:@":"]==(duration<=15));
            [self menuWillOpen:menu];
            assert(countdownTimer.valid);
            assert(keepAwake.submenu.delegate==self);
            [self menu:menu willHighlightItem:keepAwake];
            assert([countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [self menuWillOpen:keepAwake.submenu];
            [self updateCountdown];
            assert([countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [self menu:keepAwake.submenu willHighlightItem:nil];
            assert([countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [self menu:keepAwake.submenu willHighlightItem:choice];
            [self updateCountdown];
            assert([countdown.textColor isEqual:NSColor.tertiaryLabelColor]);
            // Moving into empty space clears the child highlight, but the
            // parent row still has the subdued appearance of an open submenu.
            [self menu:keepAwake.submenu willHighlightItem:nil];
            assert([countdown.textColor isEqual:NSColor.tertiaryLabelColor]);
            [self updateCountdown];
            assert([countdown.textColor isEqual:NSColor.tertiaryLabelColor]);
            NSRect bounds=NSMakeRect(0,0,228,176);
            countdown.frame=NSMakeRect(127,9,70,16);
            [self trackCountdownPointer:NSMakePoint(70,17) inBounds:bounds];
            assert([countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [self trackCountdownPointer:NSMakePoint(250,17) inBounds:bounds];
            assert([countdown.textColor isEqual:NSColor.tertiaryLabelColor]);
            [self menu:menu willHighlightItem:keepAwake];
            assert([countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [self menu:keepAwake.submenu willHighlightItem:choice];
            [self menuDidClose:keepAwake.submenu];
            assert([countdown.textColor isEqual:NSColor.selectedMenuItemTextColor]);
            [self menu:menu willHighlightItem:automatic];
            assert([countdown.textColor isEqual:NSColor.tertiaryLabelColor]);
            [self menuDidClose:menu];
            assert(!countdownTimer);
        } else assert(!countdown.superview && !countdown.stringValue.length);
        assert(choice.state && power.enabled==(duration!=0));
        assert((awakeSession.timer!=nil)==(duration>0));
        if (duration>0) assert(fabs(awakeSession.deadline.timeIntervalSinceNow-duration*60)<1);
        for (NSMenuItem *entry in automatic.submenu.itemArray) {
            assert(entry.enabled==((duration<0 || duration>1) && (entry.tag==0 || duration<0 || entry.tag<duration)));
        }
    }
    [self selectAwake:[keepAwake.submenu itemWithTag:-1]];
    [self timer:[automatic.submenu itemWithTag:30]];
    assert(awakeSession.idleMinutes==30 && automatic.state && [automatic.title isEqual:@"Hide Screen After"]);
    [self selectAwake:[keepAwake.submenu itemWithTag:30]];
    assert(!awakeSession.idleMinutes && !automatic.state && [automatic.title isEqual:@"Hide Screen After"]);
    [self timer:[automatic.submenu itemWithTag:30]];
    assert(!awakeSession.idleMinutes && !automatic.state && [automatic.title isEqual:@"Hide Screen After"]);
    [self selectAwake:[keepAwake.submenu itemWithTag:60]];
    assert(awakeSession.idleMinutes==30 && automatic.state && [automatic.submenu itemWithTag:30].state);
    [self selectAwake:[keepAwake.submenu itemWithTag:0]];
    assert(!awakeSession.idleMinutes && !automatic.enabled);
    activity=0;
    [awakeSession load];
    assert(awakeSession.choice==-1 && awakeSession.idleMinutes==30 && now()-activity<1);
    [self selectAwake:[keepAwake.submenu itemWithTag:5]];
    assert(!awakeSession.idleMinutes && automatic.enabled);
    [self timer:[automatic.submenu itemWithTag:0]];
    [self selectAwake:[keepAwake.submenu itemWithTag:30]];
    [self selectAwake:[keepAwake.submenu itemWithTag:-1]];
    assert(!awakeSession.idleMinutes && !automatic.state);
    [self selectAwake:[keepAwake.submenu itemWithTag:30]];
    [self timer:[automatic.submenu itemWithTag:10]];
    assert(awakeSession.idleMinutes==10);
    // 22 minutes into a 30-minute session, a new 10-minute delay is still valid.
    [awakeSession apply:30 until:[NSDate dateWithTimeIntervalSinceNow:8*60] originalSeconds:0];
    assert([automatic.submenu itemWithTag:10].enabled && ![automatic.submenu itemWithTag:30].enabled);
    [self timer:[automatic.submenu itemWithTag:0]];
    [self timer:[automatic.submenu itemWithTag:10]];
    assert(awakeSession.idleMinutes==10 && [automatic.submenu itemWithTag:10].state);
    [awakeSession suspendAutomaticHide]; // Clear the live delay, keeping the preference.
    NSTimer *old=awakeSession.timer;
    NSDate *end=awakeSession.deadline;
    [awakeSession load];
    assert(awakeSession.idleMinutes==10 && [end isEqual:awakeSession.deadline] && !old.valid);
    [awakeSession expire:old];
    assert(power.enabled);
    [awakeSession apply:5 until:[NSDate dateWithTimeIntervalSinceNow:65] originalSeconds:0];
    [self menuWillOpen:menu];
    assert([countdown.stringValue hasSuffix:@"1:05"]);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.2]];
    assert([countdown.stringValue hasSuffix:@"1:04"]);
    [self menuDidClose:menu];
    [awakeSession apply:5 until:[NSDate dateWithTimeIntervalSinceNow:60.5] originalSeconds:0];
    [self menuWillOpen:menu];
    assert(automatic.enabled && [automatic.submenu itemWithTag:1].enabled);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.1]];
    [self refresh];
    assert(automatic.enabled && [automatic.submenu itemWithTag:1].enabled && power.enabled);
    [self menuDidClose:menu];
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
    [self selectAwake:[keepAwake.submenu itemWithTag:60]];
    assert(awakeSession.idleMinutes==10 && automatic.state);
    [self timer:[automatic.submenu itemWithTag:0]];
    [awakeSession apply:60 until:[NSDate distantPast] originalSeconds:0];
    assert(!power.enabled);
    [self selectAwake:[keepAwake.submenu itemWithTag:30]];
    [self timer:[automatic.submenu itemWithTag:5]];
    [self toggleParent:automatic]; assert(!awakeSession.idleMinutes);
    [self toggleParent:automatic]; assert(awakeSession.idleMinutes==5);
    [self toggleParent:keepAwake]; assert(!awakeSession.choice && !awakeSession.idleMinutes);
    [self toggleParent:keepAwake]; assert(awakeSession.choice==30 && awakeSession.idleMinutes==5);
    [self selectAwake:[keepAwake.submenu itemWithTag:0]];
    [self toggleParent:keepAwake]; assert(awakeSession.choice==-1 && awakeSession.idleMinutes==5);
    // A saved 10-minute session still resumes without a menu preset.
    [self toggleParent:keepAwake];
    [prefs setInteger:10 forKey:@"LastAwakeMinutes"];
    [self toggleParent:keepAwake];
    assert(awakeSession.choice==10);
    activity=now()-12;
    [self setPause:PauseLock active:YES];
    assert(!awakeSession.timer && !power.enabled && (flow.pauses!=0));
    [self setPause:PauseSleep active:YES];
    [self setPause:PauseDisplays active:YES];
    [self setPause:PauseSaver active:YES];
    [self setPause:PauseSession active:YES];
    activity=0;
    [self tick];
    [self setPause:PauseSleep active:NO];
    [self setPause:PauseLock active:NO];
    [self setPause:PauseDisplays active:NO];
    [self setPause:PauseSession active:NO];
    assert((flow.pauses!=0) && !power.enabled && !awakeSession.timer);
    [self setPause:PauseSaver active:NO];
    assert(!(flow.pauses!=0) && power.enabled && awakeSession.timer.valid && awakeSession.deadline.timeIntervalSinceNow>599);
    assert(fabs(now()-activity-12)<.2);
    assert(countdownTilt(closeDuration)==0 && countdownTilt(closeDuration/2)>.06);
    // Custom automation durations and menu selections share one session.
    assert((![self handleCommand:@[@"awake",@"45m"]][@"error"]));
    assert(keepAwake.state && ![keepAwake.submenu itemWithTag:45]);
    [self toggleParent:keepAwake];
    assert(![[self handleCommand:@[@"status"]][@"awake"] boolValue]);
    [self toggleParent:keepAwake];
    assert([[self handleCommand:@[@"status"]][@"secondsRemaining"] integerValue]==2700);
    [self selectAwake:[keepAwake.submenu itemWithTag:15]];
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
