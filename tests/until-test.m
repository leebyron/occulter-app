#define main appmain
#import "Occulter.m"
#undef main
#import "awake-fixture.h"
#import "status-menu-fixture.h"

static NSDate *date(NSString *iso) {
    return [[NSISO8601DateFormatter new] dateFromString:iso];
}

@interface UntilTest:AppDelegate
@end
@implementation UntilTest
- (void)run {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSArray *keys=@[@"AwakeUntilMinute",@"AwakeSession",@"LastAwakeMinutes",@"IdleMinutes",@"StayAwakeOnLaunch"];
    NSMutableDictionary *original=[NSMutableDictionary dictionary];
    for (NSString *key in keys) {
        if ([prefs objectForKey:key]) original[key]=[prefs objectForKey:key];
    }
    statusMenu=[[StatusMenu alloc] initWithItem:nil session:awakeSession delegate:self];
    NSMenu *menu=statusMenu.menu;
    NSMenuItem *keepAwake=menu.itemArray.firstObject;
    NSMenuItem *toggle=[menu itemWithTitle:@"Hide Screen"];
    NSMenuItem *untilItem=[keepAwake.submenu itemWithTag:AwakeUntilTime];
    UntilRow *untilRow=(UntilRow *)untilItem.view;
    assert(menu && keepAwake.submenu.itemArray[keepAwake.submenu.numberOfItems-2]==untilItem);
    assert([keepAwake.submenu.itemArray.lastObject.title isEqualToString:@"Off"]);
    assert(keepAwake.submenu.itemArray.lastObject.tag==0);
    assert(toggle.enabled);
    // A custom duration has no matching checkmark. Only the title should move.
    [awakeSession apply:45 until:[NSDate dateWithTimeIntervalSinceNow:45*60] originalSeconds:0];
    [statusMenu menuWillOpen:keepAwake.submenu];
    assert(NSMinX(untilRow.titleLabel.frame)==menuLayout().plainInset-2 && untilRow.checkLabel.hidden);
    NSRect timeFrame=untilRow.displayField.frame;
    assert(NSHeight(untilRow.frame)==menuLayout().height);
    assert(NSMinY(timeFrame)+untilRow.displayField.lastBaselineOffsetFromBottom==
        NSMinY(untilRow.titleLabel.frame)+untilRow.titleLabel.lastBaselineOffsetFromBottom);
    assert([untilRow.displayField.textColor isEqual:menuDetailColor()]);
    [statusMenu menuDidClose:keepAwake.submenu];
    chooseMenuItem([keepAwake.submenu itemWithTag:30]);
    assert(NSMinX(untilRow.titleLabel.frame)==menuLayout().markedInset-2 && untilRow.checkLabel.hidden);
    assert(NSEqualRects(timeFrame,untilRow.displayField.frame));
    NSInteger selected=(minuteOfDay(NSCalendar.currentCalendar,NSDate.date)+60)%1440;
    [prefs setInteger:selected forKey:@"AwakeUntilMinute"];
    [prefs setInteger:0 forKey:@"IdleMinutes"];
    chooseMenuItem(untilItem);
    assert(awakeSession.choice==AwakeUntilTime && untilItem.state==NSControlStateValueOn && toggle.enabled);
    assert(NSMinX(untilRow.titleLabel.frame)==menuLayout().markedInset-2 && !untilRow.checkLabel.hidden);
    assert(awakeSession.deadline.timeIntervalSinceNow>3500 && awakeSession.deadline.timeIntervalSinceNow<=3600);
    assert([awakeSession canSelectDelay:30] && ![awakeSession canSelectDelay:120]);
    NSDate *deadline=awakeSession.deadline;
    [self setPause:PauseDisplays active:YES];
    [self setPause:PauseDisplays active:NO];
    assert([awakeSession.deadline isEqual:deadline] && awakeSession.timer.valid);
    [statusMenu toggleParent:keepAwake];
    assert(!awakeSession.deadline && !awakeSession.choice && toggle.enabled);
    [statusMenu toggleParent:keepAwake];
    assert(awakeSession.choice==AwakeUntilTime && [awakeSession.deadline isEqual:deadline]);
    [awakeSession expire:awakeSession.timer];
    assert(!awakeSession.deadline && !awakeSession.choice && toggle.enabled);
    [awakeSession apply:AwakeUntilTime until:[NSDate dateWithTimeIntervalSinceNow:8*60] originalSeconds:25*60];
    [self setPause:PauseDisplays active:YES];
    [self setPause:PauseDisplays active:NO];
    [prefs setBool:YES forKey:@"StayAwakeOnLaunch"];
    [awakeSession load];
    assert([awakeSession canSelectDelay:10] && ![awakeSession canSelectDelay:30]);
    [awakeSession apply:AwakeUntilTime until:[NSDate dateWithTimeIntervalSinceNow:8*60] originalSeconds:0];
    assert([awakeSession canSelectDelay:5] && ![awakeSession canSelectDelay:10]);
    [awakeSession stop];
    for (NSString *key in keys) {
        if (original[key]) [prefs setObject:original[key] forKey:key];
        else [prefs removeObjectForKey:key];
    }
}
@end

int main(void) {@autoreleasepool {
    NSCalendar *cal=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone=[NSTimeZone timeZoneWithName:@"America/Los_Angeles"];
    NSDate *before=date(@"2026-10-01T16:00:00Z");
    assert([nextAwakeDeadline(cal,before,600) isEqual:date(@"2026-10-01T17:00:00Z")]);
    assert([nextAwakeDeadline(cal,before,480) isEqual:date(@"2026-10-02T15:00:00Z")]);
    assert([nextAwakeDeadline(cal,before,540) isEqual:date(@"2026-10-02T16:00:00Z")]);
    NSDate *spring=nextAwakeDeadline(cal,date(@"2026-03-08T09:30:00Z"),150);
    assert([spring isEqual:date(@"2026-03-08T10:30:00Z")]);
    NSDate *fall=nextAwakeDeadline(cal,date(@"2026-11-01T07:30:00Z"),90);
    assert([fall isEqual:date(@"2026-11-01T08:30:00Z")]);
    [NSApplication sharedApplication];
    [[UntilTest new] run];
    puts("Until selection, countdown, pause and resume, midnight and daylight saving passed");
    return 0;
}}
