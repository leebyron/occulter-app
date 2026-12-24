#import "Settings/Settings.h"
#import "Settings/InputBlockingSettings.h"
#import "PreferenceKeys.h"
#import "Settings/CLIInstall.h"
#import "Settings/LoginItem.h"

#import "Input/ShortcutRegistration.h"
#import <Carbon/Carbon.h>

static const CGFloat settingsWidth=352;
static const CGFloat resetInset=12, resetHeight=32;
#ifdef OCCULTER_APP_STORE
static const CGFloat cliRowHeight=0;
#else
static const CGFloat cliRowHeight=46;
#endif
static const CGFloat baseHeight=294+cliRowHeight;
static const CGFloat expandedHeight=baseHeight+resetInset+resetHeight;
static const CGFloat pickerHeight=24;

// Keep the native push button and its pressed state. Its 32 pt frame
// includes four points above and below the visible bezel.
@interface ShortcutPicker : NSButton
@end
@implementation ShortcutPicker
- (void)drawRect:(NSRect)dirty {
    CGFloat radius=pickerHeight/2;
    NSRect bezel=NSInsetRect(self.bounds,0,(NSHeight(self.bounds)-pickerHeight)/2);
    [NSGraphicsContext saveGraphicsState];
    [[NSBezierPath bezierPathWithRoundedRect:bezel xRadius:radius yRadius:radius] addClip];
    [super drawRect:dirty];
    [NSGraphicsContext restoreGraphicsState];
}
@end

@interface DefaultsButton : NSButton
@end
@implementation DefaultsButton
- (void)drawRect:(NSRect)dirty {
    // Use the final inset radius even while the popover clips this button.
    const CGFloat radius=8;
    [[NSColor.labelColor colorWithAlphaComponent:self.highlighted?.2:.10] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius] fill];
    NSAttributedString *title=[[NSAttributedString alloc] initWithString:self.title attributes:@{NSFontAttributeName:self.font, NSForegroundColorAttributeName:NSColor.labelColor}];
    NSPoint origin=NSMakePoint((NSWidth(self.bounds)-title.size.width)/2,(NSHeight(self.bounds)-title.size.height)/2);
    [title drawAtPoint:origin];
}
@end

// Application-defined popovers leave Escape handling to the app.
@interface SettingsController : NSViewController
@property(weak) OcculterSettings *settings;
@end
@implementation SettingsController
- (void)cancelOperation:(id)sender { [self.settings close]; }
@end

@interface OcculterSettings () <NSPopoverDelegate,InputBlockingHost>
@property BOOL ignoresOutsideClicks;
@end

@implementation OcculterSettings {
@protected
    NSPopover *popover;
    NSStatusItem *statusItem;
    NSMenu *savedMenu;
    NSButton *record,*reset,*clearButton,*approval;
    NSSwitch *login,*awakeOnLaunch,*cliSwitch;
    NSPopUpButton *authenticate,*device;
    BOOL choosingDevice, selectWalkingAway, openDeviceMenu, lookingForDevices;
    NSButton *selectDevice;
    BOOL awaitingBluetooth;
    NSBox *deviceLoading;
    NSProgressIndicator *deviceSpinner;
    NSTextField *deviceProgress;
    id outsideClick;
    NSTextField *hint;
    NSArray<NSView *> *belowShortcut;
    NSTimer *resizeTimer;
    InputBlockingSettings *blocking;
    CGFloat targetHeight;
    id monitor;
    LoginItem *loginItem;
}
- (void)updateLayout {
    if (!hint) return;
    BOOL defaults=self.shortcut.isDefault &&
        !blocking.hasSelection &&
        awakeOnLaunch.state==NSControlStateValueOff && authenticate.indexOfSelectedItem==0 &&
        login.state==NSControlStateValueOn && !login.hidden;
    CGFloat height=(defaults?baseHeight:expandedHeight)+(hint.hidden?0:24);
    if (resizeTimer.valid && targetHeight==height && popover.shown) return;
    [resizeTimer invalidate];
    targetHeight=height;
    CGFloat start=popover.contentSize.height;
    reset.enabled=!defaults;
    if (!popover.shown || start==height || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        reset.hidden=defaults;
        if (start!=height) popover.contentSize=NSMakeSize(settingsWidth,height);
        return;
    }
    // All rows stay pinned to the top while the bottom edge reveals the button.
    reset.hidden=NO;
    double began=NSProcessInfo.processInfo.systemUptime;
    __weak OcculterSettings *owner=self;
    resizeTimer=[NSTimer timerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *timer) {
        OcculterSettings *s=owner;
        if (!s) { [timer invalidate]; return; }
        double t=fmin(1,(NSProcessInfo.processInfo.systemUptime-began)/.18);
        CGFloat h=round(start+(height-start)*t*t*(3-2*t));
        s->popover.contentSize=NSMakeSize(settingsWidth,h);
        if (t>=1) { [timer invalidate]; s->reset.hidden=defaults; s->reset.needsDisplay=YES; }
    }];
    [NSRunLoop.mainRunLoop addTimer:resizeTimer forMode:NSRunLoopCommonModes];
}
- (void)syncLaunchPreference {
    BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:stayAwakeOnLaunchKey];
    awakeOnLaunch.state=enabled?NSControlStateValueOn:NSControlStateValueOff;
    [self updateLayout];
}
- (void)toggleAwakeOnLaunch:(NSSwitch *)sender {
    [self stopRecording];
    [NSUserDefaults.standardUserDefaults setBool:sender.state==NSControlStateValueOn forKey:stayAwakeOnLaunchKey];
}
- (BOOL)awaitingAccess { return blocking.awaitingAccess; }
- (void)syncAuthentication {
    BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey];
    [authenticate itemAtIndex:1].enabled=self.proximity.selection.length>0;
    [authenticate selectItemAtIndex:!enabled?2:self.proximity.whenAway?1:0];
    [self updateLayout];
}
- (void)toggleAuthentication:(NSPopUpButton *)sender {
    [self stopRecording];
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    [prefs setBool:sender.indexOfSelectedItem!=2 forKey:authenticateOnRestoreKey];
    [prefs setBool:sender.indexOfSelectedItem==1 forKey:authenticateWhenAwayKey];
    if (self.preferencesChanged) self.preferencesChanged();
    [self syncAuthentication];
}
// Bluetooth display names can use nonbreaking or narrow spaces. Only fold
// them for comparison, preserving the actual name and identifier in the UI.
static BOOL nameContainsFamily(NSString *name, NSString *family) {
    if (!family.length) return NO;
    NSCharacterSet *spaces=NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSString *compact=[[name componentsSeparatedByCharactersInSet:spaces] componentsJoinedByString:@""];
    NSString *type=[[family componentsSeparatedByCharactersInSet:spaces] componentsJoinedByString:@""];
    return [compact localizedCaseInsensitiveContainsString:type];
}
static NSInteger familyOrder(NSString *family, NSString *name) {
    // A name can guide ordering for an offline device, never trust or pairing.
    if (!family.length) {
        if (nameContainsFamily(name,@"Apple Watch")) return 0;
        if (nameContainsFamily(name,@"iPhone")) return 1;
    }
    if ([family isEqual:@"Apple Watch"]) return 0;
    if ([family isEqual:@"iPhone"]) return 1;
    return 2;
}
- (void)syncDeviceControl {
    BOOL granted=self.proximity.deviceAccess==DeviceAccessGranted;
    device.hidden=lookingForDevices || !granted;
    selectDevice.hidden=lookingForDevices || granted;
}
- (void)setDeviceLookupActive:(BOOL)active {
    lookingForDevices=active;
    [self syncDeviceControl];
    deviceLoading.hidden=!active;
    if (active) [deviceSpinner startAnimation:nil];
    else [deviceSpinner stopAnimation:nil];
}
- (void)refreshDevices {
    if (!device) return;
    [self syncDeviceControl];
    if (device.hidden) { [self syncAuthentication]; return; }
    Proximity *p=self.proximity;
    [device removeAllItems];
    NSString *none=@"None";
    [device addItemWithTitle:none];
    NSCountedSet *names=[[NSCountedSet alloc] initWithArray:p.devices.allValues];
    NSString *current=p.selection;
    if (p.status) {
        [device addItemWithTitle:p.status];
        device.lastItem.enabled=NO;
        if (current || choosingDevice) [device selectItem:device.lastItem];
    }
    NSArray *keys=[p.devices.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){
        NSInteger left=familyOrder([p familyForDevice:a],p.devices[a]);
        NSInteger right=familyOrder([p familyForDevice:b],p.devices[b]);
        if (left!=right) return left<right?NSOrderedAscending:NSOrderedDescending;
        NSComparisonResult order=[p.devices[a] localizedStandardCompare:p.devices[b]];
        return order==NSOrderedSame?[a compare:b]:order;
    }];
    for (NSString *key in keys) {
        NSString *name=p.devices[key];
        if ([names countForObject:name]>1 || [name isEqual:none])
            name=[name stringByAppendingFormat:@" (%@)",[key substringToIndex:MIN(4,key.length)]];
        NSString *family=[p familyForDevice:key];
        if (family.length && !nameContainsFamily(name,family))
            name=[name stringByAppendingFormat:@" (%@)",family];
        NSMenuItem *entry=[[NSMenuItem alloc] initWithTitle:name action:NULL keyEquivalent:@""];
        entry.representedObject=key;
        [device.menu addItem:entry];
        if ([current isEqual:key]) [device selectItem:entry];
    }
    [device.menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *refresh=[[NSMenuItem alloc] initWithTitle:keys.count?@"Refresh Devices":@"Choose Device…"
        action:NULL keyEquivalent:@""];
    refresh.tag=1;
    [device.menu addItem:refresh];
    if (!current && !(choosingDevice && p.status)) [device selectItemAtIndex:0];
    [self syncAuthentication];
}
- (void)selectDevice:(id)sender {
    [self stopRecording];
    selectWalkingAway=NO;
    if (self.proximity.deviceAccess==DeviceAccessDenied) {
        // macOS won't repeat a denied prompt. Take the user to the grant.
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"]];
        return;
    }
    [self prepareDevicesFrom:statusItem];
}
- (void)finishBluetoothPrompt {
    if (!awaitingBluetooth) return;
    awaitingBluetooth=NO;
    if (!self.ignoresOutsideClicks && !blocking.awaitingAccess) popover.behavior=NSPopoverBehaviorTransient;
}
- (void)chooseWalkingDeviceFrom:(NSStatusItem *)item {
    selectWalkingAway=YES;
    [self prepareDevicesFrom:item];
}
- (void)prepareDevicesFrom:(NSStatusItem *)item {
    choosingDevice=YES;
    __weak OcculterSettings *owner=self;
    if (popover.shown) {
        // The system prompt steals focus and its Allow click is outside the
        // popover. Resume normal dismissal before the device lookup finishes.
        if (self.proximity.deviceAccess==DeviceAccessUndetermined) {
            awaitingBluetooth=YES;
            popover.behavior=NSPopoverBehaviorApplicationDefined;
        }
        [self setDeviceLookupActive:YES];
    }
    [self.proximity preparePicker:^{
        OcculterSettings *s=owner;
        if (!s || !s->choosingDevice) return;
        [s finishBluetoothPrompt];
        [s setDeviceLookupActive:YES];
        if (!s->popover.shown) [s showFrom:item];
    } ready:^{
        // Finish tracking the previous menu before presenting a new popup.
        dispatch_async(dispatch_get_main_queue(), ^{
            OcculterSettings *s=owner;
            if (!s || !s->choosingDevice) return;
            [s finishBluetoothPrompt];
            BOOL presented=s->lookingForDevices;
            [s setDeviceLookupActive:NO];
            s->openDeviceMenu=!s->device.hidden && s.proximity.devices.count>0;
            if (!presented && !s->popover.shown) [s showFrom:item];
            else {
                [s refreshDevices];
                [s openPickerIfReady];
            }
        });
    }];
}
- (void)popoverDidShow:(NSNotification *)note { [self openPickerIfReady]; }
- (void)openPickerIfReady {
    if (!openDeviceMenu || !popover.shown) return;
    openDeviceMenu=NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->popover.shown && self->choosingDevice) [self->device performClick:nil];
    });
}
- (void)chooseDevice:(NSPopUpButton *)sender {
    NSMenuItem *choice=sender.selectedItem;
    [self stopRecording];
    if (choice.tag==1) {
        [self prepareDevicesFrom:statusItem];
        return;
    }
    choosingDevice=NO;
    BOOL enable=selectWalkingAway && choice.representedObject!=nil;
    selectWalkingAway=NO;
    if ([self.proximity choose:choice.representedObject]) {
        if (enable && self.walkingDeviceChosen) self.walkingDeviceChosen();
        if (self.preferencesChanged) self.preferencesChanged();
    }
    [self refreshDevices];
}
- (instancetype)init {
    if ((self=[super init])) loginItem=[LoginItem new];
    return self;
}
- (void)syncLogin {
    LoginState state=loginItem.state;
    login.state=state==LoginOn?NSControlStateValueOn:NSControlStateValueOff;
    login.hidden=state==LoginNeedsApproval || loginItem.errorMessage!=nil;
    approval.hidden=!login.hidden;
    approval.accessibilityHelp=loginItem.errorMessage?:@"Allow Occulter in System Settings";
    [self updateLayout];
}
- (void)firstLaunch { [loginItem applyFirstLaunchDefault]; }
- (void)openLogin:(id)sender { [loginItem openLoginItems]; }
- (void)toggleLogin:(NSSwitch *)sender {
    [self stopRecording];
    [loginItem setEnabled:sender.state==NSControlStateValueOn];
    [self syncLogin];
}
- (void)message:(NSString *)text {
    hint.stringValue=text?:@"";
    if (hint.hidden!=(text==nil)) {
        for (NSView *v in belowShortcut) v.frame=NSOffsetRect(v.frame,0,text?-24:24);
        hint.hidden=!text;
    }
    [self updateLayout];
}
- (void)refreshShortcut {
    if (!record || monitor) return;
    NSString *title=self.shortcut.title;
    record.title=title.length?title:@"Set Shortcut";
    // Reserve the trailing image slot for the separately clickable clear button.
    record.imagePosition=title.length?NSImageRight:NSNoImage;
    clearButton.hidden=!title.length;
    record.accessibilityHelp=[title hasPrefix:@"◇"]?@"The diamond means Control, Option, Shift, and Command.":@"Change the keyboard shortcut.";
    [self message:nil];
}
- (void)stopRecording {
    if (monitor) [NSEvent removeMonitor:monitor];
    monitor=nil;
    [self refreshShortcut];
}
- (void)finishRecording:(BOOL)ok {
    [self stopRecording];
    if (!ok) [self message:@"Try a different keyboard shortcut."];
}
- (void)clearShortcut:(id)sender { [self finishRecording:[self.shortcut clear]]; }
- (void)reset:(id)sender {
    [self stopRecording];
    [blocking reset];
    [self cancelDeviceSetup];
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:authenticateOnRestoreKey];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:authenticateWhenAwayKey];
    if (self.preferencesChanged) self.preferencesChanged();
    [self refreshDevices];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:stayAwakeOnLaunchKey];
    [self syncLaunchPreference];
    [loginItem restoreDefault];
    [self syncLogin];
    [self finishRecording:[self.shortcut restoreDefault]];
}
- (void)capture:(id)sender {
    if (monitor) { [self stopRecording]; return; }
    record.imagePosition=NSNoImage;
    record.title=@"Press keys…";
    clearButton.hidden=YES;
    [self message:nil];
    __weak OcculterSettings *owner=self;
    monitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event){
        OcculterSettings *s=owner;
        if (!s || !s->popover.shown || event.window!=s->record.window) return event;
        if (event.keyCode==kVK_Escape) [s stopRecording];
        else if (!event.isARepeat) {
            ShortcutResult result=[s.shortcut recordEvent:event];
            if (result==ShortcutInvalid) [s message:@"Include ⌘, ⌃, or ⌥ in the shortcut."];
            else [s finishRecording:result==ShortcutAccepted];
        }
        return nil;
    }];
}
- (void)popoverWillShow:(NSNotification *)note {
    // An attached menu takes the click before the status button's action.
    // Keep it detached through the switch rollback and popover animation.
    // A popup menu can consume AppKit's transient popover dismissal.
    // Keep outside clicks working after menu tracking, except during AX setup.
    __weak OcculterSettings *owner=self;
    self.proximity.changed=^{ [owner refreshDevices]; };
    outsideClick=[NSEvent addGlobalMonitorForEventsMatchingMask:
        NSEventMaskLeftMouseDown|NSEventMaskRightMouseDown|NSEventMaskOtherMouseDown
        handler:^(NSEvent *event){ [owner dismissForOutsideClick:nil]; }];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dismissForOutsideClick:)
        name:NSApplicationDidResignActiveNotification object:NSApp];
    savedMenu=statusItem.menu;
    statusItem.menu=nil;
    statusItem.button.target=self;
    statusItem.button.action=@selector(closeFromStatusItem:);
}
- (void)dismissForOutsideClick:(NSNotification *)note {
    if (popover.shown && !self.ignoresOutsideClicks && !awaitingBluetooth && !blocking.awaitingAccess) [self close];
}
- (void)cancelDeviceSetup {
    [self finishBluetoothPrompt];
    choosingDevice=selectWalkingAway=openDeviceMenu=NO;
    [self setDeviceLookupActive:NO];
    [self.proximity cancelPicker];
}
- (void)closeFromStatusItem:(id)sender { [self close]; }
- (void)popoverDidClose:(NSNotification *)note {
    self.ignoresOutsideClicks=NO;
    statusItem.button.action=NULL;
    statusItem.button.target=nil;
    statusItem.menu=savedMenu;
    savedMenu=nil;
    statusItem=nil;
}
- (BOOL)popoverShouldClose:(NSPopover *)sender { return [blocking prepareToClose]; }
- (void)popoverWillClose:(NSNotification *)note {
    self.proximity.changed=nil;
    if (outsideClick) { [NSEvent removeMonitor:outsideClick]; outsideClick=nil; }
    [NSNotificationCenter.defaultCenter removeObserver:self name:NSApplicationDidResignActiveNotification object:NSApp];
    [self cancelDeviceSetup];
    [blocking willClose];
    [self stopRecording];
}
- (void)close {
    [self cancelDeviceSetup];
    [self stopRecording];
    if ([self popoverShouldClose:popover]) [popover close];
}
#ifndef OCCULTER_APP_STORE
- (void)syncCLI {
    cliSwitch.state=cliLinked(cliLinkPath(),cliTargetPath())?NSControlStateValueOn:NSControlStateValueOff;
}
- (void)toggleCLI:(id)sender {
    [self stopRecording];
    BOOL install=cliSwitch.state==NSControlStateValueOn;
    NSError *error=nil;
    BOOL ok=setCLILink(cliLinkPath(),cliTargetPath(),install,&error);
    [self syncCLI];
    if (!ok) {
        [self message:error.code==NSFileWriteFileExistsError?@"~/.local/bin/occulter already exists.":@"Couldn’t change ~/.local/bin/occulter."];
    }
}
#endif
- (InputBlockingSettings *)newBlockingSettings { return [InputBlockingSettings new]; }
- (void)buildPopover {
    SettingsController *controller=[SettingsController new];
    controller.settings=self;
    controller.view=[[NSView alloc] initWithFrame:NSMakeRect(0,0,settingsWidth,348+cliRowHeight)];
    controller.view.clipsToBounds=YES;
    popover=[NSPopover new];
    popover.contentViewController=controller;
    popover.delegate=self;

    NSTextField *shortcutLabel=[NSTextField labelWithString:@"Hide Screen"];
    shortcutLabel.frame=NSMakeRect(17,214,124,19);
    record=[ShortcutPicker buttonWithTitle:@"Set Shortcut" target:self action:@selector(capture:)];
    record.frame=NSMakeRect(settingsWidth-137,208,124,32);
    record.accessibilityLabel=@"Hide Screen shortcut";
    NSImage *x=[[NSImage imageWithSystemSymbolName:@"xmark.circle.fill" accessibilityDescription:@"Clear shortcut"]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightRegular]];
    clearButton=[NSButton buttonWithImage:x target:self action:@selector(clearShortcut:)];
    clearButton.bordered=NO;
    clearButton.contentTintColor=NSColor.secondaryLabelColor;
    clearButton.frame=NSMakeRect(NSMaxX(record.frame)-pickerHeight,NSMidY(record.frame)-pickerHeight/2,pickerHeight,pickerHeight);
    // Center up to the visible X, keeping its larger hit target intact.
    CGFloat reserved=pickerHeight/2+x.size.width/2-2; // AppKit adds 2 pt between title and image.
    record.image=[[NSImage alloc] initWithSize:NSMakeSize(reserved,1)];
    clearButton.accessibilityLabel=@"Clear shortcut";
    reset=[DefaultsButton buttonWithTitle:@"Restore Defaults" target:self action:@selector(reset:)];
    reset.controlSize=NSControlSizeLarge;
    reset.bordered=NO;
    // Pin this row to the top of the initial canvas.
    reset.frame=NSMakeRect(resetInset,NSHeight(controller.view.bounds)-expandedHeight+resetInset,
                           settingsWidth-2*resetInset,resetHeight);
    NSBox *line=[NSBox new];
    line.boxType=NSBoxSeparator;
    line.frame=NSMakeRect(18,200,settingsWidth-36,1);
    NSTextField *loginLabel=[NSTextField labelWithString:@"Launch at Login"];
    loginLabel.frame=NSMakeRect(17,122,100,19);
    login=[NSSwitch new];
    login.target=self;
    login.action=@selector(toggleLogin:);
    login.accessibilityLabel=loginLabel.stringValue;
    login.controlSize=NSControlSizeRegular;
    [login sizeToFit];
    [login setFrameOrigin:NSMakePoint(settingsWidth-18-NSWidth(login.frame),round(132-NSHeight(login.frame)/2))];
    NSBox *divider=[NSBox new];
    divider.boxType=NSBoxSeparator;
    divider.frame=NSMakeRect(18,154,settingsWidth-36,1);
    NSTextField *authLabel=[NSTextField labelWithString:@"Require Authentication"];
    authLabel.frame=NSMakeRect(17,168,settingsWidth-82,19);
    authenticate=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(settingsWidth-168,164,154,28) pullsDown:NO];
    authenticate.autoenablesItems=NO;
    [authenticate addItemsWithTitles:@[@"Always",@"After Being Away",@"Never"]];
    authenticate.toolTip=@"After Being Away skips the prompt only if your selected device stayed nearby.";
    authenticate.target=self;
    authenticate.action=@selector(toggleAuthentication:);
    authenticate.accessibilityLabel=authLabel.stringValue;
    authenticate.controlSize=NSControlSizeRegular;
    NSTextField *deviceLabel=[NSTextField labelWithString:@"Walking Away Device"];
    device=[[NSPopUpButton alloc] initWithFrame:NSOffsetRect(authenticate.frame,0,92) pullsDown:NO];
    selectDevice=[NSButton buttonWithTitle:@"Select Device" target:self action:@selector(selectDevice:)];
    selectDevice.frame=device.frame;
    selectDevice.toolTip=@"Allow Bluetooth access to select a walking away device.";
    // Match the popup bezel, title inset and trailing indicator column.
    deviceLoading=[[NSBox alloc] initWithFrame:NSInsetRect(device.frame,0,2)];
    deviceLoading.boxType=NSBoxCustom;
    deviceLoading.borderWidth=0;
    deviceLoading.cornerRadius=7;
    deviceLoading.fillColor=[NSColor.labelColor colorWithAlphaComponent:.07];
    deviceLoading.contentViewMargins=NSZeroSize;
    CGFloat width=NSWidth(deviceLoading.frame), height=NSHeight(deviceLoading.frame);
    deviceSpinner=[[NSProgressIndicator alloc] initWithFrame:NSMakeRect(width-24,(height-16)/2,16,16)];
    deviceSpinner.style=NSProgressIndicatorStyleSpinning;
    deviceSpinner.controlSize=NSControlSizeSmall;
    deviceProgress=[NSTextField labelWithString:@"Looking…"];
    deviceProgress.accessibilityLabel=@"Looking for devices";
    deviceProgress.font=device.font;
    deviceProgress.textColor=NSColor.secondaryLabelColor;
    deviceProgress.frame=NSMakeRect(10,(height-18)/2,width-38,18);
    [deviceLoading.contentView addSubview:deviceProgress];
    [deviceLoading.contentView addSubview:deviceSpinner];
    [self setDeviceLookupActive:lookingForDevices];
    device.autoenablesItems=NO;
    device.accessibilityLabel=deviceLabel.stringValue;
    device.toolTip=@"Used by Hide Screen After → Walking Away and Require Authentication → After Being Away.";
    device.target=self;
    device.action=@selector(chooseDevice:);
    NSBox *deviceDivider=[NSBox new];
    deviceDivider.boxType=NSBoxSeparator;
    deviceDivider.frame=NSOffsetRect(divider.frame,0,92);
    approval=[NSButton buttonWithTitle:@"Open Login Items" target:self action:@selector(openLogin:)];
    approval.frame=NSMakeRect(settingsWidth-165,116,152,32);
    NSBox *launchDivider=[NSBox new];
    launchDivider.boxType=NSBoxSeparator;
    launchDivider.frame=NSOffsetRect(divider.frame,0,-46);
    NSTextField *launchLabel=[NSTextField labelWithString:@"Stay Awake on Launch"];
    launchLabel.frame=NSOffsetRect(authLabel.frame,0,-92);
    awakeOnLaunch=[NSSwitch new];
    awakeOnLaunch.target=self;
    awakeOnLaunch.action=@selector(toggleAwakeOnLaunch:);
    awakeOnLaunch.accessibilityLabel=launchLabel.stringValue;
    awakeOnLaunch.frame=NSOffsetRect(login.frame,0,-46);
    hint=[NSTextField labelWithString:@""];
    hint.font=[NSFont systemFontOfSize:12];
    hint.textColor=NSColor.secondaryLabelColor;
    hint.frame=NSMakeRect(17,209,settingsWidth-32,18);
    hint.hidden=YES;
    NSBox *blockDivider=[NSBox new];
    blockDivider.boxType=NSBoxSeparator;
    blockDivider.frame=NSOffsetRect(divider.frame,0,46);
    blocking=[self newBlockingSettings];
    [blocking configureWithHost:self popover:popover labelFrame:authLabel.frame switchFrame:NSOffsetRect(login.frame,0,46)];
    authLabel.frame=NSMakeRect(17,168,settingsWidth-190,19);
    deviceLabel.frame=NSOffsetRect(authLabel.frame,0,92);
    for (NSView *v in @[authLabel,authenticate])
        v.frame=NSOffsetRect(v.frame,0,46);
    for (NSView *v in @[shortcutLabel,record,clearButton,line,hint])
        v.frame=NSOffsetRect(v.frame,0,92);
    belowShortcut=@[line,deviceLabel,device,selectDevice,deviceLoading,deviceDivider,authLabel,authenticate,blockDivider,divider,loginLabel,login,approval,launchDivider,launchLabel,awakeOnLaunch,hint,reset];
    belowShortcut=[belowShortcut arrayByAddingObjectsFromArray:blocking.views];
    for (NSView *v in [belowShortcut arrayByAddingObjectsFromArray:@[shortcutLabel,record,clearButton]]) {
        v.autoresizingMask=NSViewMinYMargin;
        [controller.view addSubview:v];
    }
#ifndef OCCULTER_APP_STORE
    for (NSView *v in controller.view.subviews)
        if(v!=reset) v.frame=NSOffsetRect(v.frame,0,cliRowHeight);
    NSBox *cliLine=[NSBox new];
    cliLine.boxType=NSBoxSeparator;
    cliLine.frame=NSOffsetRect(launchDivider.frame,0,-cliRowHeight);
    NSTextField *prefix=[NSTextField labelWithString:@"Install"];
    NSTextField *command=[NSTextField labelWithString:@"occulter"];
    command.font=[NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    NSTextField *suffix=[NSTextField labelWithString:@"CLI"];
    NSBox *pill=[NSBox new];
    pill.boxType=NSBoxCustom;
    pill.borderWidth=0;
    pill.fillColor=[NSColor.labelColor colorWithAlphaComponent:.08];
    pill.cornerRadius=10;
    pill.contentViewMargins=NSZeroSize;
    [pill.contentView addSubview:command];
    command.translatesAutoresizingMaskIntoConstraints=NO;
    [NSLayoutConstraint activateConstraints:@[
        [command.centerXAnchor constraintEqualToAnchor:pill.contentView.centerXAnchor],
        [command.centerYAnchor constraintEqualToAnchor:pill.contentView.centerYAnchor],
        [pill.widthAnchor constraintEqualToAnchor:command.widthAnchor constant:12],
        [pill.heightAnchor constraintEqualToConstant:20]
    ]];
    NSStackView *cliLabel=[NSStackView stackViewWithViews:@[prefix,pill,suffix]];
    cliLabel.spacing=5;
    cliLabel.alignment=NSLayoutAttributeCenterY;
    cliLabel.translatesAutoresizingMaskIntoConstraints=NO;
    cliSwitch=[NSSwitch new];
    cliSwitch.target=self;
    cliSwitch.action=@selector(toggleCLI:);
    cliSwitch.accessibilityLabel=@"Install occulter CLI";
    cliSwitch.accessibilityHelp=@"Link occulter in ~/.local/bin for use in Terminal.";
    cliSwitch.frame=NSOffsetRect(awakeOnLaunch.frame,0,-cliRowHeight);
    for(NSView *v in @[cliLine,cliSwitch]){
        v.autoresizingMask=NSViewMinYMargin;
        [controller.view addSubview:v];
    }
    belowShortcut=[belowShortcut arrayByAddingObjectsFromArray:@[cliLine,cliSwitch]];
    // Let the stack follow the switch through shortcut hints and popover resizes.
    [controller.view addSubview:cliLabel];
    [NSLayoutConstraint activateConstraints:@[
        [cliLabel.leadingAnchor constraintEqualToAnchor:launchLabel.leadingAnchor],
        [cliLabel.centerYAnchor constraintEqualToAnchor:cliSwitch.centerYAnchor]
    ]];
    [self syncCLI];
#endif
    [self refreshDevices];
    [self syncLaunchPreference];
}
- (void)showFrom:(NSStatusItem *)item onFirstLaunchOfVersion:(NSString *)version {
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    NSArray *shown=[defaults stringArrayForKey:settingsShownVersionsKey]?:@[];
    if (!version.length || [shown containsObject:version] || popover.shown) return;
    self.ignoresOutsideClicks=YES;
    [self showFrom:item];
    if (popover.shown) [defaults setObject:[shown arrayByAddingObject:version] forKey:settingsShownVersionsKey];
    else self.ignoresOutsideClicks=NO;
}
- (void)showFrom:(NSStatusItem *)item {
    if (popover.shown) { [self close]; return; }
    statusItem=item;
    NSStatusBarButton *anchor=item.button;
    if (!popover) [self buildPopover];
    popover.behavior=self.ignoresOutsideClicks?NSPopoverBehaviorApplicationDefined:NSPopoverBehaviorTransient;
#ifndef OCCULTER_APP_STORE
    [self syncCLI];
#endif
    [self stopRecording];
    if (!choosingDevice && (self.proximity.selection || self.proximity.devices.count)) {
        // A saved selection carries its own family only. Resolve the other
        // labels once per launch without requesting access or opening the menu.
        [self setDeviceLookupActive:YES];
        __weak OcculterSettings *owner=self;
        [self.proximity loadSettingsDevices:^{
            [owner setDeviceLookupActive:NO];
            [owner refreshDevices];
        }];
    }
    [self refreshDevices];
    [self syncLaunchPreference];
    [loginItem clearError];
    [self syncLogin];
    [blocking refresh];
    [NSApp activateIgnoringOtherApps:YES];
    [popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMinY];
    [record.window makeKeyWindow];
}
@end
