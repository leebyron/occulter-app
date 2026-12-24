#import <Cocoa/Cocoa.h>
#import "Display/DisplayHelperProtocol.h"

CGDisplayFadeReservationToken emergencyBlack(void);
/// On protected owner loss, confirm system lock or install an emergency
/// curtain before permitting the helper to restore any display.
void lockAfterCrash(void);
