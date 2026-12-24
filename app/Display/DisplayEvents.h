#import <Cocoa/Cocoa.h>

__attribute__((format(printf,1,2)))
void displayLog(const char *format,...);
/// One observer for the menu process. Rescan the inventory on every batch,
/// including batches with no added IDs. Cancel before shutting down.
dispatch_source_t observeDisplayEvents(dispatch_queue_t queue,void (^notify)(NSSet<NSNumber *> *));
void cancelDisplayObservation(dispatch_source_t source);
