#import "Settings/Settings.h"
#import "Settings/DevicePicker.h"
#import "Settings/InputBlockingSettings.h"
#import "PreferenceKeys.h"
#import "Settings/CLIInstall.h"
#import "Settings/LoginItem.h"

#import "Input/ShortcutRegistration.h"
#import <Sparkle/Sparkle.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat minimumWidth=360, labelGap=18;
#ifdef OCCULTER_APP_STORE
static const CGFloat extraRowHeight=0;
#else
static const CGFloat extraRowHeight=46;
#endif
static const CGFloat baseHeight=294+2*extraRowHeight;
static const CGFloat pickerHeight=24, pickerRadius=7, arrowInset=14;

// Keep the native push button and its pressed state. Its 32 pt frame
// includes four points above and below the visible bezel.
@interface ShortcutPicker : NSButton
@end
@implementation ShortcutPicker
- (void)drawRect:(NSRect)dirty {
    NSRect bezel=NSInsetRect(self.bounds,0,(NSHeight(self.bounds)-pickerHeight)/2);
    [NSGraphicsContext saveGraphicsState];
    [[NSBezierPath bezierPathWithRoundedRect:bezel xRadius:pickerRadius yRadius:pickerRadius] addClip];
    [super drawRect:dirty];
    [NSGraphicsContext restoreGraphicsState];
}
@end

static CGFloat pixelOffset(NSView *view) {
    return .5/(view.window.backingScaleFactor?:1);
}

// AppKit centers the chevron tip on a pixel. The clear symbol normally
// straddles two columns. Shift only its drawing, keeping the 24 pt hit area.
@interface ShortcutClearButton : NSButton
@end
@implementation ShortcutClearButton
- (void)drawRect:(NSRect)dirty {
    CGFloat x=NSMidX(self.bounds)+pixelOffset(self), y=NSMidY(self.bounds);
    [(self.highlighted?NSColor.labelColor:NSColor.secondaryLabelColor) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x-6,y-6,12,12)] fill];
    NSBezierPath *cross=[NSBezierPath bezierPath];
    cross.lineWidth=1;
    cross.lineCapStyle=NSLineCapStyleRound;
    for (int sign=-1;sign<=1;sign+=2) {
        [cross moveToPoint:NSMakePoint(x-2.25,y+sign*2.25)];
        [cross lineToPoint:NSMakePoint(x+2.25,y-sign*2.25)];
    }
    [NSColor.controlBackgroundColor setStroke];
    [cross stroke];
}
@end

// Keep the native animation and align its axis with the same pixel as the X.
@interface DeviceSpinner : NSProgressIndicator
@end
@implementation DeviceSpinner
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    self.layer.sublayerTransform=CATransform3DMakeTranslation(pixelOffset(self),0,0);
}
@end

// Application-defined popovers leave Escape handling to the app.
@interface SettingsController : NSViewController
@property(weak) OcculterSettings *settings;
@end
@implementation SettingsController
- (void)cancelOperation:(id)sender { [self.settings close]; }
@end

static CGFloat panelWidth(CGFloat label, CGFloat picker, CGFloat loginLabel, CGFloat approval,
                          CGFloat switchLabel, CGFloat toggle) {
    CGFloat row=MAX(label+picker+14,MAX(loginLabel+approval+13,switchLabel+toggle+18));
    return MAX(minimumWidth,ceil(17+labelGap+row));
}

@interface OcculterSettings () <NSPopoverDelegate,InputBlockingHost>
@property BOOL ignoresOutsideClicks;
@end

@implementation OcculterSettings {
@protected
    NSPopover *popover;
    NSStatusItem *statusItem;
    NSMenu *savedMenu;
    NSButton *record,*clearButton,*approval;
    NSSwitch *login,*awakeOnLaunch,*cliSwitch,*automaticUpdate;
    NSPopUpButton *authenticate;
    DevicePicker *device;
    BOOL choosingDevice, selectWalkingAway, openDeviceMenu, lookingForDevices;
    NSButton *selectDevice;
    NSTimer *presenceTimer;
    BOOL awaitingBluetooth;
    NSBox *deviceLoading;
    NSProgressIndicator *deviceSpinner;
    NSTextField *deviceProgress;
    id outsideClick;
    NSTextField *hint;
    NSArray<NSView *> *belowShortcut;
    NSTimer *resizeTimer;
    InputBlockingSettings *blocking;
    CGFloat targetHeight,settingsWidth;
    id monitor;
    LoginItem *loginItem;
}
- (void)updateLayout {
    if (!hint) return;
    CGFloat height=baseHeight+(hint.hidden?0:24);
    if (resizeTimer.valid && targetHeight==height && popover.shown) return;
    [resizeTimer invalidate];
    targetHeight=height;
    CGFloat start=popover.contentSize.height;
    if (!popover.shown || start==height || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        if (start!=height || popover.contentSize.width!=settingsWidth) popover.contentSize=NSMakeSize(settingsWidth,height);
        return;
    }
    double began=NSProcessInfo.processInfo.systemUptime;
    __weak OcculterSettings *owner=self;
    resizeTimer=[NSTimer timerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *timer) {
        OcculterSettings *s=owner;
        if (!s) { [timer invalidate]; return; }
        double t=fmin(1,(NSProcessInfo.processInfo.systemUptime-began)/.18);
        CGFloat h=round(start+(height-start)*t*t*(3-2*t));
        s->popover.contentSize=NSMakeSize(s->settingsWidth,h);
        if (t>=1) [timer invalidate];
    }];
    [NSRunLoop.mainRunLoop addTimer:resizeTimer forMode:NSRunLoopCommonModes];
}
- (void)toggleAutomaticUpdate:(NSSwitch *)sender {
    [self stopRecording];
    self.updater.automaticallyChecksForUpdates=sender.state==NSControlStateValueOn;
}
- (void)syncLaunchPreference {
    automaticUpdate.state=self.updater.automaticallyChecksForUpdates?NSControlStateValueOn:NSControlStateValueOff;
    BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:stayAwakeOnLaunchKey];
    awakeOnLaunch.state=enabled?NSControlStateValueOn:NSControlStateValueOff;
}
- (void)toggleAwakeOnLaunch:(NSSwitch *)sender {
    [self stopRecording];
    [NSUserDefaults.standardUserDefaults setBool:sender.state==NSControlStateValueOn forKey:stayAwakeOnLaunchKey];
}
- (BOOL)awaitingAccess { return blocking.awaitingAccess; }
- (void)syncAuthentication {
    BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:authenticateOnRestoreKey];
    BOOL selected=self.proximity.selection.length>0;
    [authenticate itemAtIndex:AfterBeingAway].enabled=selected;
    [authenticate itemAtIndex:WhileAway].enabled=selected;
    [authenticate selectItemAtIndex:enabled?self.proximity.awayPolicy:3];
}
- (void)toggleAuthentication:(NSPopUpButton *)sender {
    [self stopRecording];
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    NSInteger choice=sender.indexOfSelectedItem;
    [prefs setBool:choice!=3 forKey:authenticateOnRestoreKey];
    [prefs setInteger:choice==3?AwayDisabled:choice forKey:authenticateWhenAwayKey];
    if (self.preferencesChanged) self.preferencesChanged();
    [self updatePresence];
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
- (void)updatePresence {
    [device updatePresence];
}
- (void)refreshDevices {
    if (!device) return;
    [self syncDeviceControl];
    if (device.hidden) { [self syncAuthentication]; return; }
    Proximity *p=self.proximity;
    [device removeAllItems];
    NSString *none=NSLocalizedString(@"None",nil);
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
        entry.view=[[DeviceRow alloc] initWithName:name picker:device];
        [device.menu addItem:entry];
        if ([current isEqual:key]) [device selectItem:entry];
    }
    [device.menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *refresh=[[NSMenuItem alloc] initWithTitle:keys.count?NSLocalizedString(@"Refresh Devices",nil):NSLocalizedString(@"Choose Device…",nil)
        action:NULL keyEquivalent:@""];
    refresh.tag=1;
    [device.menu addItem:refresh];
    if (!current && !(choosingDevice && p.status)) [device selectItemAtIndex:0];
    [self updatePresence];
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
    approval.accessibilityHelp=loginItem.errorMessage?:NSLocalizedString(@"Allow Occulter in System Settings",nil);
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
    record.title=title.length?title:NSLocalizedString(@"Set Shortcut",nil);
    // Reserve the trailing image slot for the separately clickable clear button.
    record.imagePosition=title.length?NSImageRight:NSNoImage;
    clearButton.hidden=!title.length;
    record.accessibilityHelp=[title hasPrefix:@"✦"]?NSLocalizedString(@"The four-pointed star means Control, Option, Shift, and Command.",nil):NSLocalizedString(@"Change the keyboard shortcut.",nil);
    [self message:nil];
}
- (void)stopRecording {
    if (monitor) [NSEvent removeMonitor:monitor];
    monitor=nil;
    [self refreshShortcut];
}
- (void)finishRecording:(BOOL)ok {
    [self stopRecording];
    if (!ok) [self message:NSLocalizedString(@"Try a different keyboard shortcut.",nil)];
}
- (void)clearShortcut:(id)sender { [self finishRecording:[self.shortcut clear]]; }
- (void)capture:(id)sender {
    if (monitor) { [self stopRecording]; return; }
    record.imagePosition=NSNoImage;
    record.title=NSLocalizedString(@"Press keys…",nil);
    clearButton.hidden=YES;
    [self message:nil];
    __weak OcculterSettings *owner=self;
    monitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event){
        OcculterSettings *s=owner;
        if (!s || !s->popover.shown || event.window!=s->record.window) return event;
        if (event.keyCode==kVK_Escape) [s stopRecording];
        else if (!event.isARepeat) {
            ShortcutResult result=[s.shortcut recordEvent:event];
            if (result==ShortcutInvalid) [s message:NSLocalizedString(@"Include ⌘, ⌃, or ⌥ in the shortcut.",nil)];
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
    // Opening and dismissing the dropdown must not reset signal history.
    self.proximity.previewingDevices=YES;
    [self updatePresence];
    // Silence can change presence without a Bluetooth callback. Refresh
    // only while visible, including while AppKit tracks the open menu.
    presenceTimer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){
        [owner updatePresence];
    }];
    [NSRunLoop.mainRunLoop addTimer:presenceTimer forMode:NSRunLoopCommonModes];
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
    self.proximity.previewingDevices=NO;
    [presenceTimer invalidate]; presenceTimer=nil;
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
        [self message:error.code==NSFileWriteFileExistsError?NSLocalizedString(@"~/.local/bin/occulter already exists.",nil):NSLocalizedString(@"Couldn’t change ~/.local/bin/occulter.",nil)];
    }
}
#endif
- (InputBlockingSettings *)newBlockingSettings { return [InputBlockingSettings new]; }
- (void)buildPopover {
    SettingsController *controller=[SettingsController new];
    controller.settings=self;
    controller.view=[[NSView alloc] initWithFrame:NSMakeRect(0,0,minimumWidth,348+2*extraRowHeight)];
    controller.view.clipsToBounds=YES;
    popover=[NSPopover new];
    popover.contentViewController=controller;
    popover.delegate=self;

    NSTextField *shortcutLabel=[NSTextField labelWithString:NSLocalizedString(@"Hide Screen",nil)];
    record=[ShortcutPicker buttonWithTitle:NSLocalizedString(@"Set Shortcut",nil) target:self action:@selector(capture:)];
    NSTextField *loginLabel=[NSTextField labelWithString:NSLocalizedString(@"Launch at Login",nil)];
    login=[NSSwitch new];
    login.controlSize=NSControlSizeRegular;
    [login sizeToFit];
    NSTextField *authLabel=[NSTextField labelWithString:NSLocalizedString(@"Require Authentication",nil)];
    authenticate=[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [authenticate addItemsWithTitles:@[NSLocalizedString(@"Always",nil),NSLocalizedString(@"After Being Away",nil),NSLocalizedString(@"While Away",nil),NSLocalizedString(@"Never",nil)]];
    authenticate.controlSize=NSControlSizeRegular;
    NSTextField *deviceLabel=[NSTextField labelWithString:NSLocalizedString(@"Walking Away Device",nil)];
    selectDevice=[NSButton buttonWithTitle:NSLocalizedString(@"Select Device",nil) target:self action:@selector(selectDevice:)];
    deviceProgress=[NSTextField labelWithString:NSLocalizedString(@"Looking…",nil)];
    approval=[NSButton buttonWithTitle:NSLocalizedString(@"Open Login Items",nil) target:self action:@selector(openLogin:)];
    NSTextField *launchLabel=[NSTextField labelWithString:NSLocalizedString(@"Stay Awake on Launch",nil)];
    blocking=[self newBlockingSettings];
    deviceProgress.font=authenticate.font;
    [blocking configureWithHost:self popover:popover];
#ifndef OCCULTER_APP_STORE
    NSTextField *updateLabel=[NSTextField labelWithString:NSLocalizedString(@"Automatically Update",nil)];
    // Keep the command pill in the position chosen by the translator.
    NSString *installTitle=NSLocalizedString(@"Install %@ CLI",nil);
    NSArray<NSString *> *parts=[installTitle componentsSeparatedByString:@"%@"];
    NSCharacterSet *spaces=NSCharacterSet.whitespaceCharacterSet;
    NSTextField *command=[NSTextField labelWithString:@"occulter"];
    command.font=[NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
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
    NSStackView *cliLabel=[NSStackView new];
    cliLabel.orientation=NSUserInterfaceLayoutOrientationHorizontal;
    NSString *prefix=[parts.firstObject stringByTrimmingCharactersInSet:spaces];
    NSString *suffix=[parts.lastObject stringByTrimmingCharactersInSet:spaces];
    if (prefix.length) [cliLabel addArrangedSubview:[NSTextField labelWithString:prefix]];
    [cliLabel addArrangedSubview:pill];
    if (suffix.length) [cliLabel addArrangedSubview:[NSTextField labelWithString:suffix]];
    cliLabel.spacing=5;
    cliLabel.alignment=NSLayoutAttributeCenterY;
    cliLabel.translatesAutoresizingMaskIntoConstraints=NO;
#endif
    // Measure once per panel, before Bluetooth supplies user-defined names.
    // Include hidden alternatives so switching states never moves the columns.
    CGFloat switchLabelWidth=launchLabel.intrinsicContentSize.width;
    switchLabelWidth=MAX(switchLabelWidth,blocking.labelWidth);
#ifndef OCCULTER_APP_STORE
    switchLabelWidth=MAX(switchLabelWidth,updateLabel.intrinsicContentSize.width);
    switchLabelWidth=MAX(switchLabelWidth,cliLabel.fittingSize.width);
#endif
    CGFloat controlWidth=MAX(168,MAX(selectDevice.intrinsicContentSize.width,deviceProgress.intrinsicContentSize.width+38));
    controlWidth=MAX(controlWidth,record.intrinsicContentSize.width);
    controlWidth=MAX(controlWidth,[NSLocalizedString(@"Press keys…",nil) sizeWithAttributes:@{NSFontAttributeName:record.font}].width+24);
    for (NSMenuItem *item in authenticate.itemArray)
        controlWidth=MAX(controlWidth,[item.title sizeWithAttributes:@{NSFontAttributeName:authenticate.font}].width+38);
    controlWidth=ceil(controlWidth);
    CGFloat approvalWidth=ceil(MAX(152,approval.intrinsicContentSize.width));
    NSArray *labels=@[shortcutLabel,deviceLabel,authLabel];
    CGFloat columnWidth=0;
    for (NSTextField *label in labels) columnWidth=MAX(columnWidth,label.intrinsicContentSize.width);
    settingsWidth=panelWidth(columnWidth,controlWidth,loginLabel.intrinsicContentSize.width,
        approvalWidth,switchLabelWidth,NSWidth(login.frame));

    NSRect pickerFrame=NSMakeRect(settingsWidth-14-controlWidth,164,controlWidth,28);
    authenticate.frame=pickerFrame;
    authLabel.frame=NSMakeRect(17,168,NSMinX(pickerFrame)-labelGap-17,19);
    shortcutLabel.frame=NSOffsetRect(authLabel.frame,0,46);
    approval.frame=NSMakeRect(settingsWidth-13-approvalWidth,116,approvalWidth,32);
    loginLabel.frame=NSMakeRect(17,122,NSMinX(approval.frame)-labelGap-17,19);
    record.frame=NSInsetRect(NSOffsetRect(pickerFrame,0,46),0,-2);
    record.accessibilityLabel=NSLocalizedString(@"Hide Screen shortcut",nil);
    clearButton=[ShortcutClearButton buttonWithTitle:@"" target:self action:@selector(clearShortcut:)];
    clearButton.bordered=NO;
    clearButton.frame=NSMakeRect(NSMaxX(record.frame)-arrowInset-pickerHeight/2,NSMidY(record.frame)-pickerHeight/2,pickerHeight,pickerHeight);
    // Center up to the visible X, keeping its larger hit target intact.
    CGFloat reserved=arrowInset+6-2; // AppKit adds 2 pt between title and image.
    record.image=[[NSImage alloc] initWithSize:NSMakeSize(reserved,1)];
    clearButton.accessibilityLabel=NSLocalizedString(@"Clear shortcut",nil);
    NSBox *line=[NSBox new];
    line.boxType=NSBoxSeparator;
    line.frame=NSMakeRect(18,200,settingsWidth-36,1);
    login.target=self;
    login.action=@selector(toggleLogin:);
    login.accessibilityLabel=loginLabel.stringValue;
    [login setFrameOrigin:NSMakePoint(settingsWidth-18-NSWidth(login.frame),round(132-NSHeight(login.frame)/2))];
    NSBox *divider=[NSBox new];
    divider.boxType=NSBoxSeparator;
    divider.frame=NSMakeRect(18,154,settingsWidth-36,1);
    authenticate.autoenablesItems=NO;
    authenticate.toolTip=NSLocalizedString(@"After Being Away checks whether your device stayed nearby. While Away dismisses the prompt when your device returns.",nil);
    authenticate.target=self;
    authenticate.action=@selector(toggleAuthentication:);
    authenticate.accessibilityLabel=authLabel.stringValue;
    device=[[DevicePicker alloc] initWithFrame:NSOffsetRect(pickerFrame,0,92) pullsDown:NO];
    device.proximity=self.proximity;
    selectDevice.frame=device.frame;
    selectDevice.toolTip=NSLocalizedString(@"Allow Bluetooth access to select a walking away device.",nil);
    // Match the popup bezel, title inset and trailing indicator column.
    deviceLoading=[[NSBox alloc] initWithFrame:NSInsetRect(device.frame,0,2)];
    deviceLoading.boxType=NSBoxCustom;
    deviceLoading.borderWidth=0;
    deviceLoading.cornerRadius=pickerRadius;
    deviceLoading.fillColor=[NSColor.labelColor colorWithAlphaComponent:.07];
    deviceLoading.contentViewMargins=NSZeroSize;
    CGFloat width=NSWidth(deviceLoading.frame), height=NSHeight(deviceLoading.frame);
    deviceSpinner=[[DeviceSpinner alloc] initWithFrame:NSMakeRect(width-arrowInset-8,(height-16)/2,16,16)];
    deviceSpinner.wantsLayer=YES;
    deviceSpinner.style=NSProgressIndicatorStyleSpinning;
    deviceSpinner.controlSize=NSControlSizeSmall;
    deviceProgress.accessibilityLabel=NSLocalizedString(@"Looking for devices",nil);
    deviceProgress.textColor=NSColor.secondaryLabelColor;
    deviceProgress.frame=NSMakeRect(10,(height-18)/2,width-38,18);
    [deviceLoading.contentView addSubview:deviceProgress];
    [deviceLoading.contentView addSubview:deviceSpinner];
    [self setDeviceLookupActive:lookingForDevices];
    device.autoenablesItems=NO;
    device.accessibilityLabel=deviceLabel.stringValue;
    device.target=self;
    device.action=@selector(chooseDevice:);
    NSBox *deviceDivider=[NSBox new];
    deviceDivider.boxType=NSBoxSeparator;
    deviceDivider.frame=NSOffsetRect(divider.frame,0,92);
    NSBox *launchDivider=[NSBox new];
    launchDivider.boxType=NSBoxSeparator;
    launchDivider.frame=NSOffsetRect(divider.frame,0,-46);
    NSRect switchLabel=NSMakeRect(17,168,NSMinX(login.frame)-labelGap-17,19);
    [blocking layoutWithLabelFrame:switchLabel switchFrame:NSOffsetRect(login.frame,0,46)];
    launchLabel.frame=NSOffsetRect(switchLabel,0,-92);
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
    deviceLabel.frame=NSOffsetRect(authLabel.frame,0,92);
    for (NSView *v in @[authLabel,authenticate])
        v.frame=NSOffsetRect(v.frame,0,46);
    for (NSView *v in @[shortcutLabel,record,clearButton,line,hint])
        v.frame=NSOffsetRect(v.frame,0,92);
    belowShortcut=@[line,deviceLabel,device,selectDevice,deviceLoading,deviceDivider,authLabel,authenticate,blockDivider,divider,loginLabel,login,approval,launchDivider,launchLabel,awakeOnLaunch,hint];
    belowShortcut=[belowShortcut arrayByAddingObjectsFromArray:blocking.views];
    for (NSView *v in [belowShortcut arrayByAddingObjectsFromArray:@[shortcutLabel,record,clearButton]]) {
        v.autoresizingMask=NSViewMinYMargin;
        [controller.view addSubview:v];
    }
#ifndef OCCULTER_APP_STORE
    for (NSView *v in controller.view.subviews)
        v.frame=NSOffsetRect(v.frame,0,2*extraRowHeight);
    NSBox *updateLine=[NSBox new];
    updateLine.boxType=NSBoxSeparator;
    updateLine.frame=NSOffsetRect(launchDivider.frame,0,-extraRowHeight);
    updateLabel.frame=NSOffsetRect(launchLabel.frame,0,-extraRowHeight);
    automaticUpdate=[NSSwitch new];
    automaticUpdate.target=self;
    automaticUpdate.action=@selector(toggleAutomaticUpdate:);
    automaticUpdate.accessibilityLabel=updateLabel.stringValue;
    automaticUpdate.frame=NSOffsetRect(awakeOnLaunch.frame,0,-extraRowHeight);
    NSBox *cliLine=[NSBox new];
    cliLine.boxType=NSBoxSeparator;
    cliLine.frame=NSOffsetRect(updateLine.frame,0,-extraRowHeight);
    cliSwitch=[NSSwitch new];
    cliSwitch.target=self;
    cliSwitch.action=@selector(toggleCLI:);
    cliSwitch.accessibilityLabel=[NSString stringWithFormat:installTitle,command.stringValue];
    cliSwitch.accessibilityHelp=NSLocalizedString(@"Link occulter in ~/.local/bin for use in Terminal.",nil);
    cliSwitch.frame=NSOffsetRect(automaticUpdate.frame,0,-extraRowHeight);
    NSArray *extraViews=@[updateLine,updateLabel,automaticUpdate,cliLine,cliSwitch];
    for(NSView *v in extraViews){
        v.autoresizingMask=NSViewMinYMargin;
        [controller.view addSubview:v];
    }
    belowShortcut=[belowShortcut arrayByAddingObjectsFromArray:extraViews];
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
    [self updateLayout];
}
- (void)showFrom:(NSStatusItem *)item onFirstLaunchOfSchema:(NSUInteger)schema {
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    NSArray *shown=[defaults stringArrayForKey:settingsShownVersionsKey]?:@[];
    // Earlier builds recorded app versions. Both releases already showed schema 1.
    if (schema==1 && ([shown containsObject:@"0.123"] || [shown containsObject:@"0.124"])) return;
    NSString *version=[NSString stringWithFormat:@"schema-%lu",(unsigned long)schema];
    if ([shown containsObject:version] || popover.shown) return;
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
