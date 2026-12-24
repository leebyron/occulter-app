#import "InputBlockingSettings.h"
#import "PreferenceKeys.h"
#import "CLIInstall.h"
#import <ServiceManagement/ServiceManagement.h>

static NSDictionary *defaultShortcut(void) {
    return @{@"key":@(kVK_ANSI_S),@"mods":@(controlKey|optionKey|cmdKey),@"name":@"S"};
}
static NSString *shortcutTitle(NSDictionary *combination) {
    if (!combination) return @"Unavailable";
    if (!combination.count) return @"";
    unsigned mods=[combination[@"mods"] unsignedIntValue];
    if (mods==(controlKey|optionKey|shiftKey|cmdKey))
        return [@"◇" stringByAppendingString:combination[@"name"]];
    return [NSString stringWithFormat:@"%@%@%@%@%@",mods&controlKey?@"⌃":@"",
        mods&optionKey?@"⌥":@"",mods&shiftKey?@"⇧":@"",mods&cmdKey?@"⌘":@"",combination[@"name"]];
}
static NSDictionary *recordedShortcut(NSEvent *event) {
    NSEventModifierFlags f=event.modifierFlags;
    UInt32 mods=(f&NSEventModifierFlagControl?controlKey:0) |
        (f&NSEventModifierFlagOption?optionKey:0) |
        (f&NSEventModifierFlagShift?shiftKey:0) |
        (f&NSEventModifierFlagCommand?cmdKey:0);
    if (!(mods&(controlKey|optionKey|cmdKey))) return nil;
    NSString *name=@{@(kVK_Space):@"Space",@(kVK_Return):@"↩",@(kVK_Tab):@"⇥",
        @(kVK_Delete):@"⌫",@(kVK_LeftArrow):@"←",@(kVK_RightArrow):@"→",
        @(kVK_UpArrow):@"↑",@(kVK_DownArrow):@"↓"}[@(event.keyCode)];
    if (!name) {
        name=[event charactersByApplyingModifiers:0].uppercaseString;
        if (!name.length) return nil;
        unichar c=[name characterAtIndex:0];
        if (c>=NSF1FunctionKey && c<=NSF20FunctionKey)
            name=[NSString stringWithFormat:@"F%d",c-NSF1FunctionKey+1];
        else if (c<32 || c==127 || (c>=0xf700 && c<=0xf8ff)) return nil;
    }
    return @{@"key":@(event.keyCode),@"mods":@(mods),@"name":name};
}

static const CGFloat settingsWidth=320;
static const CGFloat resetInset=12, resetHeight=32;
#ifdef OCCULTER_APP_STORE
static const CGFloat cliRowHeight=0;
#else
static const CGFloat cliRowHeight=46;
#endif
static const CGFloat baseHeight=248+cliRowHeight;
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

@interface OcculterSettings : NSObject <NSPopoverDelegate,InputBlockingHost> {
    NSPopover *popover;
    NSStatusItem *statusItem;
    NSMenu *savedMenu;
    NSButton *record,*reset,*clearButton,*approval;
    NSSwitch *login,*authenticate,*awakeOnLaunch,*cliSwitch;
    NSTextField *hint;
    NSArray<NSView *> *belowShortcut;
    NSTimer *resizeTimer;
    InputBlockingSettings *blocking;
    CGFloat targetHeight;
    id monitor;
    NSString *loginError;
}
@property(copy) BOOL (^apply)(NSDictionary *);
@property(copy) NSString *current;
@property(readonly) BOOL awaitingAccess;
@end

@implementation OcculterSettings
- (void)updateLayout {
    if (!hint) return;
    BOOL defaults=[self.current isEqual:shortcutTitle(defaultShortcut())] &&
        !blocking.hasSelection &&
        awakeOnLaunch.state==NSControlStateValueOff && authenticate.state==NSControlStateValueOn && login.state==NSControlStateValueOn && !login.hidden;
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
    if ((authenticate.state==NSControlStateValueOn)!=enabled)
        authenticate.state=enabled?NSControlStateValueOn:NSControlStateValueOff;
    [self updateLayout];
}
- (void)toggleAuthentication:(NSSwitch *)sender {
    [self stopRecording];
    [NSUserDefaults.standardUserDefaults setBool:sender.state==NSControlStateValueOn forKey:authenticateOnRestoreKey];
    [self syncAuthentication];
}
- (void)syncLogin {
    [self displayLoginStatus:SMAppService.mainAppService.status];
}
- (void)displayLoginStatus:(SMAppServiceStatus)state {
    BOOL pending=state==SMAppServiceStatusRequiresApproval;
    BOOL enabled=state==SMAppServiceStatusEnabled;
    if ((login.state==NSControlStateValueOn)!=enabled)
        login.state=enabled?NSControlStateValueOn:NSControlStateValueOff;
    login.hidden=pending;
    approval.hidden=!pending;
    if (loginError) { login.hidden=YES; approval.hidden=NO; }
    approval.accessibilityHelp=loginError?:@"Allow Occulter in System Settings";
    [self updateLayout];
}
- (void)setLogin:(BOOL)enabled {
    SMAppService *service=SMAppService.mainAppService;
    NSError *error=nil;
    BOOL ok=enabled?[service registerAndReturnError:&error]:[service unregisterAndReturnError:&error];
    loginError=ok?nil:error.localizedDescription;
    if (!ok) NSLog(@"Login item: %@",error);
    [self syncLogin];
}
- (void)firstLaunch {
    NSUserDefaults *prefs=NSUserDefaults.standardUserDefaults;
    if (![prefs boolForKey:loginDefaultAppliedKey]) {
        SMAppServiceStatus status=SMAppService.mainAppService.status;
        if (status==SMAppServiceStatusNotRegistered || status==SMAppServiceStatusNotFound)
            [self setLogin:YES];
        [prefs setBool:YES forKey:loginDefaultAppliedKey];
    }
    fprintf(stderr,"Login item status %ld\n",(long)SMAppService.mainAppService.status);
}
- (void)openLogin:(id)sender { [SMAppService openSystemSettingsLoginItems]; }
- (void)toggleLogin:(NSSwitch *)sender {
    [self stopRecording];
    if (SMAppService.mainAppService.status==SMAppServiceStatusRequiresApproval) {
        [self openLogin:nil]; [self syncLogin]; return;
    }
    [self setLogin:sender.state==NSControlStateValueOn];
}
- (void)message:(NSString *)text {
    hint.stringValue=text?:@"";
    if (hint.hidden!=(text==nil)) {
        for (NSView *v in belowShortcut) v.frame=NSOffsetRect(v.frame,0,text?-24:24);
        hint.hidden=!text;
    }
    [self updateLayout];
}
- (void)stopRecording {
    if (monitor) [NSEvent removeMonitor:monitor];
    monitor=nil;
    record.title=self.current.length?self.current:@"Set Shortcut";
    // Reserve the trailing image slot for the separately clickable clear button.
    record.imagePosition=self.current.length?NSImageRight:NSNoImage;
    clearButton.hidden=!self.current.length;
    record.accessibilityHelp=[self.current hasPrefix:@"◇"]?@"The diamond means Control, Option, Shift, and Command.":@"Change the keyboard shortcut.";
    [self message:nil];
}
- (void)accept:(NSDictionary *)choice {
    BOOL ok=self.apply(choice);
    [self stopRecording];
    if (!ok) [self message:@"Try a different keyboard shortcut."];
}
- (void)clearShortcut:(id)sender { [self accept:@{}]; }
- (void)restoreLoginDefault {
    loginError=nil;
    SMAppServiceStatus state=SMAppService.mainAppService.status;
    if (state==SMAppServiceStatusEnabled || state==SMAppServiceStatusRequiresApproval)
        [self syncLogin];
    else
        [self setLogin:YES];
}
- (void)reset:(id)sender {
    [self stopRecording];
    [blocking reset];
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:authenticateOnRestoreKey];
    [self syncAuthentication];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:stayAwakeOnLaunchKey];
    [self syncLaunchPreference];
    [self restoreLoginDefault];
    [self accept:defaultShortcut()];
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
            NSDictionary *choice=recordedShortcut(event);
            if (choice) [s accept:choice];
            else [s message:@"Include ⌘, ⌃, or ⌥ in the shortcut."];
        }
        return nil;
    }];
}
- (void)popoverWillShow:(NSNotification *)note {
    // An attached menu takes the click before the status button's action.
    // Keep it detached through the switch rollback and popover animation.
    savedMenu=statusItem.menu;
    statusItem.menu=nil;
    statusItem.button.target=self;
    statusItem.button.action=@selector(closeFromStatusItem:);
}
- (void)closeFromStatusItem:(id)sender { [self close]; }
- (void)popoverDidClose:(NSNotification *)note {
    statusItem.button.action=NULL;
    statusItem.button.target=nil;
    statusItem.menu=savedMenu;
    savedMenu=nil;
    statusItem=nil;
}
- (BOOL)popoverShouldClose:(NSPopover *)sender { return [blocking prepareToClose]; }
- (void)popoverWillClose:(NSNotification *)note {
    [blocking willClose];
    [self stopRecording];
}
- (void)close {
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
    NSViewController *controller=[NSViewController new];
    controller.view=[[NSView alloc] initWithFrame:NSMakeRect(0,0,settingsWidth,302+cliRowHeight)];
    controller.view.clipsToBounds=YES;
    popover=[NSPopover new];
    popover.contentViewController=controller;
    popover.behavior=NSPopoverBehaviorTransient;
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
    NSTextField *authLabel=[NSTextField labelWithString:@"Authenticate to Show Screen"];
    authLabel.frame=NSMakeRect(17,168,settingsWidth-82,19);
    authenticate=[NSSwitch new];
    authenticate.target=self;
    authenticate.action=@selector(toggleAuthentication:);
    authenticate.accessibilityLabel=authLabel.stringValue;
    authenticate.controlSize=NSControlSizeRegular;
    [authenticate sizeToFit];
    authenticate.frame=NSOffsetRect(login.frame,0,46);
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
    [blocking configureWithHost:self popover:popover labelFrame:authLabel.frame switchFrame:authenticate.frame];
    for (NSView *v in @[shortcutLabel,record,clearButton,line,authLabel,authenticate,hint])
        v.frame=NSOffsetRect(v.frame,0,46);
    belowShortcut=@[line,authLabel,authenticate,blockDivider,divider,loginLabel,login,approval,launchDivider,launchLabel,awakeOnLaunch,hint,reset];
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
    [self syncAuthentication];
    [self syncLaunchPreference];
}
- (void)showFrom:(NSStatusItem *)item {
    if (popover.shown) { [self close]; return; }
    statusItem=item;
    NSStatusBarButton *anchor=item.button;
    if (!popover) [self buildPopover];
#ifndef OCCULTER_APP_STORE
    [self syncCLI];
#endif
    [self stopRecording];
    [self syncAuthentication];
    [self syncLaunchPreference];
    loginError=nil;
    [self syncLogin];
    [blocking refresh];
    [NSApp activateIgnoringOtherApps:YES];
    [popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMinY];
    [record.window makeKeyWindow];
}
@end
