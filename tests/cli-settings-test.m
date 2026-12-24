#import "Settings/CLIInstall.h"
#include <assert.h>
static NSString *testLink;
#define cliLinkPath() testLink
#define cliTargetPath() @"/bin/echo"
#import <ApplicationServices/ApplicationServices.h>
#define AXIsProcessTrusted() true
#import "Input/AccessibilityPermission.m"
#import "Input/InputBlocker.h"
#import "Settings/Settings.m"

#import "shortcut-fixture.h"

@interface EnabledLoginItem : LoginItem
@end
@implementation EnabledLoginItem
- (LoginState)state { return LoginOn; }
@end

@interface PickerDevices : Proximity
@property DeviceAccess access;
@property(copy) void (^grant)(void), (^finish)(void);
@end
@implementation PickerDevices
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
@interface TestDeviceButton : NSPopUpButton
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
    assert(NSMidY(awakeOnLaunch.frame)-NSMidY(cliSwitch.frame)==46);
    assert(NSMaxX(label.frame)<NSMinX(cliSwitch.frame));
    for (NSView *part in label.arrangedSubviews) {
        NSRect frame=[pane convertRect:part.bounds fromView:part];
        assert(NSWidth(frame)>0 && fabs(NSMidY(frame)-NSMidY(cliSwitch.frame))<=1);
    }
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
    assert(reset.hidden && cliSwitch.state==NSControlStateValueOff);
    assert([record.title isEqual:@"⌃⌥⌘S"] && !clearButton.hidden);
    [self clearShortcut:nil];
    assert([record.title isEqual:@"Set Shortcut"] && clearButton.hidden && !reset.hidden);
    [self reset:nil];
    assert([record.title isEqual:@"⌃⌥⌘S"] && !clearButton.hidden && reset.hidden);
    assert(!blockInput.state && NSMidY(authenticate.frame)-NSMidY(blockInput.frame)==46);
    assert(NSMidY(blockInput.frame)-NSMidY(login.frame)==46);
    assert(![authenticate itemAtIndex:1].enabled && authenticate.indexOfSelectedItem==0);
    assert([[device itemTitleAtIndex:0] isEqual:@"None"]);
    assert([[device itemTitleAtIndex:8] isEqual:@"None (0005)"]);
    assert(device.indexOfSelectedItem==0 && NSMidY(device.frame)-NSMidY(authenticate.frame)==46);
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
    assert(deviceProgress.intrinsicContentSize.width<=NSWidth(deviceProgress.frame));
    __block NSUInteger selections=0;
    self.walkingDeviceChosen=^{ selections++; };
    selectWalkingAway=YES;
    [device selectItemAtIndex:2];
    [self chooseDevice:device];
    selectWalkingAway=YES;
    [device itemAtIndex:1].representedObject=@"removed";
    [device selectItemAtIndex:1];
    [self chooseDevice:device];
    assert(selections==1 && [self.proximity.selection isEqual:@"2222"] && [authenticate itemAtIndex:1].enabled && reset.hidden && !reset.enabled);
    [authenticate selectItemAtIndex:1];
    [self toggleAuthentication:authenticate];
    assert(self.proximity.whenAway && [NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey]);
    assert(!reset.hidden);
    [self reset:nil];
    assert(reset.hidden && !self.proximity.whenAway && authenticate.indexOfSelectedItem==0);
    assert([self.proximity.selection isEqual:@"2222"] && device.indexOfSelectedItem==2);
    [device selectItemAtIndex:1];
    [self chooseDevice:device];
    assert(reset.hidden && [self.proximity.selection isEqual:@"1111"]);
    [authenticate selectItemAtIndex:1];
    [self toggleAuthentication:authenticate];
    [device selectItemAtIndex:0];
    [self chooseDevice:device];
    assert(!self.proximity.selection && !self.proximity.whenAway && authenticate.indexOfSelectedItem==0);
    [authenticate selectItemAtIndex:2];
    [self toggleAuthentication:authenticate];
    assert(![NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey]);
    [self reset:nil];
    assert(reset.hidden && authenticate.indexOfSelectedItem==0);
    InputBlocker.requested=YES;
    [blocking refresh];
    assert(!reset.hidden && blockInput.state);
    [self reset:nil];
    assert(reset.hidden && !blockInput.state && !InputBlocker.requested);
    [self checkCLIRow];
    [self message:@"Shortcut unavailable"];
    [self checkCLIRow];
    [self message:nil];
    [self checkCLIRow];
    assert([cliSwitch.accessibilityLabel isEqual:@"Install occulter CLI"]);
    cliSwitch.state=NSControlStateValueOn;
    [self toggleCLI:cliSwitch];
    [self updateLayout];
    assert(reset.hidden && cliLinked(testLink,@"/bin/echo"));
    awakeOnLaunch.state=NSControlStateValueOn;
    [self updateLayout];
    assert(!reset.hidden);
    [self checkCLIRow];
    [self reset:nil];
    assert(reset.hidden && cliSwitch.state==NSControlStateValueOn && cliLinked(testLink,@"/bin/echo"));
    cliSwitch.state=NSControlStateValueOff;
    [self toggleCLI:cliSwitch];
    assert(reset.hidden && !cliLinked(testLink,@"/bin/echo"));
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
    puts("Device selection and CLI installation independent of Restore Defaults");
}
@end

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"AuthenticateOnRestore":@YES}];
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    testLink=[dir stringByAppendingPathComponent:@"occulter"];
    [[CLISettingsTest new] run];
    rmdir(dir.fileSystemRepresentation);
    return 0;
}}
