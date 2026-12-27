#define main appmain
#import "Occulter.m"
#undef main
#import "status-menu-fixture.h"

@interface UpdateTest : AppDelegate
@end
@implementation UpdateTest
- (void)run {
    statusMenu=[[StatusMenu alloc] initWithItem:nil session:awakeSession delegate:self];
    NSMenu *menu=statusMenu.menu;
    NSMenuItem *restart=[menu itemWithTitle:@"Restart to Update"];
    assert(restart && restart.hidden && [menu indexOfItem:restart]==[menu indexOfItemWithTitle:@"Quit"]+1);
    __block unsigned installs=0;
    assert([self updater:(id)self willInstallUpdateOnQuit:(id)self immediateInstallationBlock:^{ installs++; }]);
    assert(!restart.hidden);
    for (SessionPhase phase=HidingScreen; phase<PhaseCount; phase++) {
        flow.phase=phase;
        [statusMenu refresh];
        assert(restart.hidden);
        [self restartToUpdate:nil]; // A stale click after menu tracking.
    }
    flow.phase=Awake;
    flow.requiresAuth=YES;
    assert(![self canRestartToUpdate]);
    flow.requiresAuth=NO;
    flow.pauses=PauseLock;
    assert(![self canRestartToUpdate]);
    flow.pauses=0;
    [statusMenu refresh];
    assert(!restart.hidden && !installs);
    chooseMenuItem(restart);
    [self restartToUpdate:nil];
    assert(installs==1 && restart.hidden && [self dark:0]==HideUnavailable);
    [self updater:(id)self didAbortWithError:[NSError errorWithDomain:@"test" code:1 userInfo:nil]];
    assert(!restarting && restart.hidden);
}
@end
int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    [[UpdateTest new] run];
    puts("Update staging, restart and hidden-screen exclusions passed");
}}
