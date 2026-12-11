#include <Security/Authorization.h>
#include <stdbool.h>

OSStatus SetLidSleepWithAuthorization(AuthorizationRef authorization, bool enabled);

#include <stdint.h>

bool IsClamshellChangeMessage(uint32_t messageType);
bool CanLockScreen(void);
void LockScreen(void);
