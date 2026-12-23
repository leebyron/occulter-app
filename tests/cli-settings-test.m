#import "CLIInstall.h"
#include <assert.h>
static NSString *testLink;
#define cliLinkPath() testLink
#define cliTargetPath() @"/bin/echo"
#define main appmain
#import "Shade.m"
#undef main

@interface CLISettingsTest : ShadeSettings
@end
@implementation CLISettingsTest
- (void)restoreLoginDefault {}
- (void)run {
    self.current=shortcutTitle(defaultShortcut());
    self.apply=^BOOL(NSDictionary *choice){ return YES; };
    [self buildPopover];
    [self displayLoginStatus:SMAppServiceStatusEnabled];
    [self stopRecording];
    assert(reset.hidden && cliSwitch.state==NSControlStateValueOff);
    assert([cliSwitch.accessibilityLabel isEqual:@"Install occulter CLI"]);
    cliSwitch.state=NSControlStateValueOn;
    [self toggleCLI:cliSwitch];
    [self updateLayout];
    assert(reset.hidden && cliLinked(testLink,@"/bin/echo"));
    awakeOnLaunch.state=NSControlStateValueOn;
    [self updateLayout];
    assert(!reset.hidden);
    [self reset:nil];
    assert(reset.hidden && cliSwitch.state==NSControlStateValueOn && cliLinked(testLink,@"/bin/echo"));
    cliSwitch.state=NSControlStateValueOff;
    [self toggleCLI:cliSwitch];
    assert(reset.hidden && !cliLinked(testLink,@"/bin/echo"));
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
