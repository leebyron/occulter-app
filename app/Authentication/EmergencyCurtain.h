/// Install the surviving helper’s fallback before brightness returns. Keep it in
/// place until the system lock is confirmed or native authentication succeeds.
void prepareEmergency(void);
/// Enter the fallback event loop only if preparation was necessary.
void runEmergencyIfNeeded(void);
