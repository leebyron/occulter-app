static BOOL guardBeforeRestore(int command,void (*lockNow)(void)) {
    if (command==ShowCurtain) return YES;
    if (command!=EndProtection) lockNow();
    return NO;
}
static void watchCurtain(int input,int output,void (*lockNow)(void)) {
    if (!sendGuardCommand(output,WatchingCurtain) || guardCommand(input)!=EndProtection) lockNow();
}
