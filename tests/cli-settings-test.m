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

@interface CLISettingsTest : OcculterSettings
@end
@implementation CLISettingsTest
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
    [self buildPopover];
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
    puts("CLI installation independent of Restore Defaults");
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
