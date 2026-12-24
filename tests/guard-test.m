#import <Cocoa/Cocoa.h>
#import "Authentication/CurtainActions.h"
#import "Display/CrashGuard.h"
#include <assert.h>
#import "guard-fixture.h"
#include <sys/wait.h>
static int locks;
static void didLock(void){ locks++; }
int main(){@autoreleasepool{
    signal(SIGPIPE,SIG_IGN);
    NSNotificationCenter *center=[NSNotificationCenter new];
    __block BOOL locked=NO;
    __block int requests=0;
    trySystemLock(^BOOL{ return locked; },^{
        requests++;
        [center postNotificationName:@"com.apple.screenIsLocked" object:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,30000000),dispatch_get_main_queue(),^{
            locked=YES;
            [center postNotificationName:@"com.apple.screenIsLocked" object:nil];
        });
    },center,.5,4);
    assert(locked && requests==1);
    locked=NO; requests=0;
    trySystemLock(^BOOL{ return locked; },^{
        if (++requests==2) locked=YES;
    },center,.02,4);
    assert(locked && requests==2);
    requests=0;
    assert(!trySystemLock(^BOOL{return NO;},^{requests++;},center,.005,4) && requests==4);
    puts("Early notification rejected; confirmed lock and missed notification fallback passed");
    for(int phase=0;phase<4;phase++){
        int f[2],r[2],status;
        assert(!pipe(f) && !pipe(r));
        pid_t child=fork(); assert(child>=0);
        if(!child){
            close(f[1]);close(r[0]);
            if(guardBeforeRestore(guardCommand(f[0]),didLock))watchCurtain(f[0],r[1],didLock);
            _exit(locks);
        }
        close(f[0]);close(r[1]);
        if(phase==1)assert(sendGuardCommand(f[1],EndProtection));
        if(phase>=2){
            assert(sendGuardCommand(f[1],ShowCurtain));
            assert(guardCommand(r[0])==WatchingCurtain);
            if(phase==3)assert(sendGuardCommand(f[1],EndProtection));
        }
        close(f[1]);close(r[0]);
        assert(waitpid(child,&status,0)==child && WIFEXITED(status));
        assert(WEXITSTATUS(status)==(phase%2==0));
    }
    puts("EOF locks during blackout and prompt; authorized handoffs disarm.");
}}
