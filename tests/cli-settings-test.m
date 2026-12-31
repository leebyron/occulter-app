#import "Settings/CLIInstall.h"
#include <assert.h>
static NSString *testLink;
#define cliLinkPath() testLink
#define cliTargetPath() @"/bin/echo"
#import <ApplicationServices/ApplicationServices.h>
#define AXIsProcessTrusted() true
#import "Input/AccessibilityPermission.m"
#import "Input/InputBlocker.h"
static BOOL longLabels;
static NSString *testTranslation(NSString *key) {
    if (longLabels && [key isEqual:@"Require Authentication"]) return @"Authentifizierung zum Einblenden erforderlich";
    if (longLabels && [key isEqual:@"After Being Away"]) return @"Nach längerer Abwesenheit";
    return key;
}
#undef NSLocalizedString
#define NSLocalizedString(key,comment) testTranslation(key)
#import "Settings/Settings.m"

#import "shortcut-fixture.h"

@interface TestUpdater : NSObject
@property BOOL automaticallyChecksForUpdates;
@end
@implementation TestUpdater
@end

@interface EnabledLoginItem : LoginItem
@end
@implementation EnabledLoginItem
- (LoginState)state { return LoginOn; }
@end

@interface PickerDevices : Proximity
@property DeviceAccess access;
@property PresenceSnapshot simulatedPresence,otherPresence;
@property(copy) void (^grant)(void), (^finish)(void);
@end
@implementation PickerDevices
- (PresenceSnapshot)presenceForDevice:(NSString *)key {
    if (self.previewingDevices && [key isEqual:@"1111"]) return self.otherPresence;
    return [key isEqual:self.selection]?self.simulatedPresence:(PresenceSnapshot){PresenceNoSignal,0,0};
}
- (DeviceAccess)deviceAccess { return self.access; }
- (NSDictionary *)devices { return @{@"1111":@"Watch",@"2222":@"Watch",@"0001":@"Air",@"0002":@"Phone",@"0003":@"Accessory",@"0005":@"None",
    @"3333":@"Zoe’s Apple\u00A0Watch",@"0004":@"Zoe’s IPHONE"}; }
- (NSString *)familyForDevice:(NSString *)key {
    if ([key isEqual:@"0002"] || [key isEqual:@"0004"]) return @"iPhone";
    if ([key hasPrefix:@"0"]) return nil;
    return @"Apple Watch";
}
- (void)preparePicker:(void (^)(void))looking ready:(void (^)(void))ready {
    self.finish=ready;
    self.grant=looking;
}
- (void)requestDevices { assert(0 && "Unexpected Bluetooth request"); }
@end

@interface TestPopover : NSPopover
@property BOOL dismissed;
@end
@implementation TestPopover
- (BOOL)isShown { return !self.dismissed; }
- (void)close { self.dismissed=YES; }
@end
@interface TestDeviceButton : DevicePicker
@property BOOL opened;
@end
@implementation TestDeviceButton
- (void)performClick:(id)sender { self.opened=YES; }
@end

@interface CLISettingsTest : OcculterSettings
@end
@implementation CLISettingsTest
- (void)showFrom:(NSStatusItem *)item {
    assert(lookingForDevices && device.hidden);
    ((TestPopover *)popover).dismissed=NO;
    [self popoverDidShow:[NSNotification notificationWithName:NSPopoverDidShowNotification object:popover]];
}
- (void)checkCLIRow {
    NSView *pane=popover.contentViewController.view;
    pane.frameSize=popover.contentSize;
    [pane layoutSubtreeIfNeeded];
    NSStackView *label=nil;
    for (NSView *view in pane.subviews)
        if ([view isKindOfClass:NSStackView.class]) label=(NSStackView *)view;
    assert(label.arrangedSubviews.count==3);
    assert(NSEqualRects(automaticUpdate.frame,NSOffsetRect(awakeOnLaunch.frame,0,-46)));
    assert(NSEqualRects(cliSwitch.frame,NSOffsetRect(automaticUpdate.frame,0,-46)));
    assert(NSMinY(cliSwitch.frame)>=0);
    assert(NSMaxX(label.frame)<NSMinX(cliSwitch.frame));
    for (NSView *part in label.arrangedSubviews) {
        NSRect frame=[pane convertRect:part.bounds fromView:part];
        assert(NSWidth(frame)>0 && fabs(NSMidY(frame)-NSMidY(cliSwitch.frame))<=1);
    }
}
- (void)checkLongLabels {
    self.shortcut=[TestShortcutSelection new];
    self.proximity=[PickerDevices new];
    [self buildPopover];
    assert(popover.contentSize.width>minimumWidth && NSWidth(authenticate.frame)>168);
    assert(NSMaxX(authenticate.frame)==popover.contentSize.width-14);
    assert(NSEqualRects(device.frame,NSOffsetRect(authenticate.frame,0,46)));
    assert(NSMidX(clearButton.frame)==NSMaxX(device.frame)-14);
    assert(NSWidth(record.frame)==NSWidth(device.frame));
    BOOL found=NO;
    for (NSView *view in belowShortcut) {
        if (![view isKindOfClass:NSTextField.class]) continue;
        NSTextField *label=(NSTextField *)view;
        if (![label.stringValue isEqual:authenticate.accessibilityLabel]) continue;
        found=YES;
        assert(label.intrinsicContentSize.width<=NSWidth(label.frame));
        assert(NSMaxX(label.frame)+labelGap<=NSMinX(authenticate.frame));
    }
    assert(found);
    NSSize size=popover.contentSize;
    [self message:@"Shortcut unavailable"];
    assert(popover.contentSize.width==size.width && popover.contentSize.height==size.height+24);
    [self message:nil];
    assert(NSEqualSizes(popover.contentSize,size));
}
- (void)run {
    self.shortcut=[TestShortcutSelection new];
    PickerDevices *devices=[PickerDevices new];
    self.proximity=devices;
    [self buildPopover];
    assert(!devices.grant && !devices.finish);
    assert(!selectDevice.hidden && device.hidden && deviceLoading.hidden);
    assert([selectDevice.title isEqual:@"Select Device"] && NSEqualRects(selectDevice.frame,device.frame));
    devices.access=DeviceAccessGranted;
    [self refreshDevices];
    assert(selectDevice.hidden && !device.hidden);
    NSSwitch *blockInput=(id)blocking.views.lastObject;
    // AppKit resolves the stack's constraints once the pane has a window.
    NSWindow *window=[[NSWindow alloc] initWithContentRect:popover.contentViewController.view.bounds
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.contentView=popover.contentViewController.view;
    loginItem=[EnabledLoginItem new];
    [self syncLogin];
    [self stopRecording];
    assert(cliSwitch.state==NSControlStateValueOff);
    self.updater=(id)[TestUpdater new];
    assert([automaticUpdate.accessibilityLabel isEqual:@"Automatically Update"]);
    automaticUpdate.state=NSControlStateValueOn;
    [self toggleAutomaticUpdate:automaticUpdate];
    assert(self.updater.automaticallyChecksForUpdates);
    automaticUpdate.state=NSControlStateValueOff;
    [self syncLaunchPreference];
    assert(automaticUpdate.state==NSControlStateValueOn);
    automaticUpdate.state=NSControlStateValueOff;
    [self toggleAutomaticUpdate:automaticUpdate];
    assert(!self.updater.automaticallyChecksForUpdates);
    NSSize initialSize=popover.contentSize;
    assert([record.title isEqual:@"⌃⌥⌘S"] && !clearButton.hidden);
    [self clearShortcut:nil];
    assert([record.title isEqual:@"Set Shortcut"] && clearButton.hidden);
    self.shortcut=[TestShortcutSelection new];
    [self refreshShortcut];
    assert([record.title isEqual:@"⌃⌥⌘S"] && !clearButton.hidden);
    assert(!blockInput.state && NSMidY(authenticate.frame)-NSMidY(blockInput.frame)==46);
    assert(NSMidY(blockInput.frame)-NSMidY(login.frame)==46);
    assert(![authenticate itemAtIndex:1].enabled && ![authenticate itemAtIndex:2].enabled && authenticate.indexOfSelectedItem==0);
    assert([[device itemTitleAtIndex:0] isEqual:@"None"]);
    assert([[device itemTitleAtIndex:8] isEqual:@"None (0005)"]);
    assert(device.indexOfSelectedItem==0 && NSEqualRects(device.frame,NSOffsetRect(authenticate.frame,0,46)));
    assert(NSWidth(authenticate.frame)==168);
    assert(NSEqualRects(NSInsetRect(record.frame,0,2),NSOffsetRect(device.frame,0,46)));
    assert(NSMidX(clearButton.frame)==NSMaxX(device.frame)-14);
    assert(NSMidY(clearButton.frame)==NSMidY(record.frame));
    for (NSView *view in belowShortcut) {
        if (![view isKindOfClass:NSTextField.class]) continue;
        NSTextField *label=(NSTextField *)view;
        if ([label.stringValue isEqual:@"Require Authentication"] || [label.stringValue isEqual:@"Walking Away Device"]) {
            assert(NSMaxX(label.frame)+18<=NSMinX(authenticate.frame));
            assert(label.intrinsicContentSize.width<=NSWidth(label.frame));
        }
    }
    assert(![[device itemTitleAtIndex:1] isEqual:[device itemTitleAtIndex:2]]);
    assert([[device itemTitleAtIndex:2] hasSuffix:@" (Apple Watch)"]);
    assert([[device itemTitleAtIndex:3].precomposedStringWithCompatibilityMapping isEqual:@"Zoe’s Apple Watch"]);
    assert([[device itemTitleAtIndex:4] isEqual:@"Phone (iPhone)"]);
    assert([[device itemTitleAtIndex:5] isEqual:@"Zoe’s IPHONE"]);
    assert([[device itemTitleAtIndex:6] isEqual:@"Accessory"]);
    assert([[device itemTitleAtIndex:7] isEqual:@"Air"]);
    assert([[authenticate itemTitleAtIndex:1] isEqual:@"After Being Away"]);
    assert(!device.hidden && deviceLoading.hidden);
    assert(nameContainsFamily(@"Lee’s Apple\u202FWatch",@"Apple Watch"));
    assert(nameContainsFamily(@"Lee’s APPLE  Watch",@"Apple Watch"));
    assert(!nameContainsFamily(@"Lee’s Watch",@"Apple Watch"));
    assert(familyOrder(nil,@"Lee’s Apple\u00A0Watch")==0 && familyOrder(nil,@"iPhone")==1);
    assert(NSEqualRects(deviceLoading.frame,NSInsetRect(device.frame,0,2)));
    assert(NSMidY(deviceSpinner.frame)==NSMidY(deviceProgress.frame));
    assert(NSMidX(deviceSpinner.frame)+NSMinX(deviceLoading.frame)==NSMidX(clearButton.frame));
    assert(deviceProgress.intrinsicContentSize.width<=NSWidth(deviceProgress.frame));
    __block NSUInteger selections=0;
    self.walkingDeviceChosen=^{ selections++; };
    selectWalkingAway=YES;
    [device selectItemAtIndex:2];
    [self chooseDevice:device];
    NSMenuItem *selected=device.selectedItem;
    assert(!devices.previewingDevices);
    [self popoverWillShow:[NSNotification notificationWithName:NSPopoverWillShowNotification object:popover]];
    assert(devices.previewingDevices);
    DeviceRow *row=(DeviceRow *)selected.view;
    assert([row.accessibilityHelp containsString:@"Monitoring off"]);
    assert(!device.toolTip && !selected.toolTip && ![device itemAtIndex:0].view);
    for (NSUInteger index=1;index<=8;index++) {
        DeviceRow *entry=(DeviceRow *)[device itemAtIndex:index].view;
        assert([entry.indicator isEqual:NSColor.systemGrayColor]);
        NSRect region=entry.indicatorRegion;
        assert(NSWidth(region)==NSHeight(entry.bounds) && NSMinX(region)==5);
    }
    NSArray *colors=@[NSColor.systemGreenColor,NSColor.systemYellowColor,NSColor.systemRedColor,NSColor.systemGrayColor];
    DevicePresence states[]={PresenceNearby,PresenceDistant,PresenceAway,PresenceNoSignal};
    for (NSUInteger i=0;i<colors.count;i++) {
        devices.simulatedPresence=(PresenceSnapshot){states[i],i?-85:-54,i==3?6:3};
        [self updatePresence];
        assert(selected==device.selectedItem && [row.accessibilityHelp isEqual:device.accessibilityHelp]);
        assert([row.indicator isEqual:colors[i]]);
        assert([((DeviceRow *)[device itemAtIndex:1].view).indicator isEqual:NSColor.systemGrayColor]);
        if (!i) assert([device.accessibilityHelp isEqual:@"Nearby  -54 dBm"]);
    }
    assert([row.accessibilityHelp isEqual:@"No signal  -85 dBm 6s ago"]);
    devices.simulatedPresence=(PresenceSnapshot){PresenceNearby,-55,4};
    [self updatePresence];
    assert([row.accessibilityHelp isEqual:@"Nearby  -55 dBm 4s ago"]);
    devices.otherPresence=(PresenceSnapshot){PresenceDistant,-76,1};
    for (int i=0;i<2;i++) {
        [NSNotificationCenter.defaultCenter postNotificationName:NSMenuDidBeginTrackingNotification object:device.menu];
        [NSNotificationCenter.defaultCenter postNotificationName:NSMenuDidEndTrackingNotification object:device.menu];
        assert(devices.previewingDevices && [row.indicator isEqual:NSColor.systemGreenColor]);
        assert([((DeviceRow *)[device itemAtIndex:1].view).indicator isEqual:NSColor.systemYellowColor]);
    }
    [self popoverWillClose:[NSNotification notificationWithName:NSPopoverWillCloseNotification object:popover]];
    assert(!devices.previewingDevices && !presenceTimer);
    selectWalkingAway=YES;
    [device itemAtIndex:1].representedObject=@"removed";
    [device selectItemAtIndex:1];
    [self chooseDevice:device];
    assert(selections==1 && [self.proximity.selection isEqual:@"2222"] && [authenticate itemAtIndex:1].enabled);
    [authenticate selectItemAtIndex:1];
    [self toggleAuthentication:authenticate];
    assert(self.proximity.awayPolicy==AfterBeingAway && [NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey]);
    [authenticate selectItemAtIndex:0];
    [self toggleAuthentication:authenticate];
    assert(!self.proximity.awayPolicy && authenticate.indexOfSelectedItem==0);
    assert([self.proximity.selection isEqual:@"2222"] && device.indexOfSelectedItem==2);
    [device selectItemAtIndex:1];
    [self chooseDevice:device];
    assert([self.proximity.selection isEqual:@"1111"]);
    assert([authenticate itemAtIndex:2].enabled && [[authenticate itemTitleAtIndex:2] isEqual:@"While Away"]);
    [authenticate selectItemAtIndex:2];
    [self toggleAuthentication:authenticate];
    assert(self.proximity.awayPolicy==WhileAway && authenticate.indexOfSelectedItem==2);
    assert([NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey]);
    [device selectItemAtIndex:0];
    [self chooseDevice:device];
    assert(!device.selectedItem.view && !device.selectedItem.toolTip);
    assert(!self.proximity.selection && !self.proximity.awayPolicy && authenticate.indexOfSelectedItem==0);
    [authenticate selectItemAtIndex:3];
    [self toggleAuthentication:authenticate];
    assert(![NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey]);
    [authenticate selectItemAtIndex:0];
    [self toggleAuthentication:authenticate];
    assert(authenticate.indexOfSelectedItem==0);
    InputBlocker.requested=YES;
    [blocking refresh];
    assert(blockInput.state);
    InputBlocker.requested=NO;
    [blocking refresh];
    assert(!blockInput.state && !InputBlocker.requested);
    [self checkCLIRow];
    [self message:@"Shortcut unavailable"];
    [self checkCLIRow];
    [self message:nil];
    [self checkCLIRow];
    assert([cliSwitch.accessibilityLabel isEqual:@"Install occulter CLI"]);
    cliSwitch.state=NSControlStateValueOn;
    [self toggleCLI:cliSwitch];
    assert(cliLinked(testLink,@"/bin/echo"));
    awakeOnLaunch.state=NSControlStateValueOn;
    [self toggleAwakeOnLaunch:awakeOnLaunch];
    assert(NSEqualSizes(initialSize,popover.contentSize));
    [self checkCLIRow];
    awakeOnLaunch.state=NSControlStateValueOff;
    [self toggleAwakeOnLaunch:awakeOnLaunch];
    assert(cliSwitch.state==NSControlStateValueOn && cliLinked(testLink,@"/bin/echo"));
    cliSwitch.state=NSControlStateValueOff;
    [self toggleCLI:cliSwitch];
    assert(!cliLinked(testLink,@"/bin/echo"));
    [self checkCLIRow];
    window.contentView=nil;
    TestPopover *panel=[TestPopover new];
    TestDeviceButton *picker=[TestDeviceButton new];
    popover=panel;
    device=picker;
    devices.access=DeviceAccessUndetermined;
    [self refreshDevices];
    assert(!selectDevice.hidden && picker.hidden);
    [selectDevice performClick:nil];
    assert(awaitingBluetooth && selectDevice.hidden && picker.hidden && !deviceLoading.hidden);
    [self dismissForOutsideClick:nil];
    assert(panel.shown && panel.behavior==NSPopoverBehaviorApplicationDefined);
    devices.access=DeviceAccessGranted;
    devices.grant();
    assert(!awaitingBluetooth && panel.behavior==NSPopoverBehaviorTransient && !deviceLoading.hidden);
    devices.finish();
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
    assert(picker.opened && !picker.hidden && selectDevice.hidden && deviceLoading.hidden);
    [picker selectItemAtIndex:1];
    [self chooseDevice:picker];
    assert(selections==1 && [devices.selection isEqual:@"1111"]);
    assert([NSUserDefaults.standardUserDefaults boolForKey:walkingSetupKey]);
    [devices choose:nil];
    picker.opened=NO;
    devices.access=DeviceAccessUndetermined;
    [self refreshDevices];
    [selectDevice performClick:nil];
    devices.access=DeviceAccessDenied;
    devices.finish();
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
    assert(!awaitingBluetooth && !selectDevice.hidden && deviceLoading.hidden && !picker.opened);
    [self dismissForOutsideClick:nil];
    assert(panel.dismissed);
    devices.access=DeviceAccessGranted;
    [picker removeAllItems];
    [self chooseWalkingDeviceFrom:nil];
    assert(panel.dismissed && !picker.opened);
    [(PickerDevices *)self.proximity grant]();
    assert(panel.shown);
    assert(!picker.opened && picker.hidden && !deviceLoading.hidden);
    [self refreshDevices];
    assert(!picker.numberOfItems && !picker.opened);
    [(PickerDevices *)self.proximity finish]();
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
    assert(picker.opened && !picker.hidden && deviceLoading.hidden && hint.hidden);
    [picker selectItemAtIndex:1];
    [self chooseDevice:picker];
    assert(selections==2 && hint.hidden);
    [self dismissForOutsideClick:nil];
    assert(panel.dismissed && !choosingDevice);
    picker.opened=NO;
    [self chooseWalkingDeviceFrom:nil];
    [(PickerDevices *)self.proximity grant]();
    [self dismissForOutsideClick:nil];
    [(PickerDevices *)self.proximity finish]();
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
    assert(panel.dismissed && !picker.opened && deviceLoading.hidden);
    [self.proximity choose:nil];
    puts("Device selection, settings layout and CLI installation passed");
}
@end

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"AuthenticateOnRestore":@YES}];
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    testLink=[dir stringByAppendingPathComponent:@"occulter"];
    [[CLISettingsTest new] run];
    longLabels=YES;
    [[CLISettingsTest new] checkLongLabels];
    rmdir(dir.fileSystemRepresentation);
    return 0;
}}
