#include "Administrator.h"
#include <stdio.h>
#include <dlfcn.h>
#include <IOKit/IOMessage.h>
#include <IOKit/pwr_mgt/IOPM.h>

OSStatus SetLidSleepWithAuthorization(AuthorizationRef authorization, bool enabled) {
    char all[] = "-a";
    char setting[] = "disablesleep";
    char value[] = {enabled ? '0' : '1', '\0'};
    char *arguments[] = {all, setting, value, NULL};
    FILE *output = NULL;

    // This session-based API is deprecated but supports a local app without an installed daemon.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    OSStatus status = AuthorizationExecuteWithPrivileges(
        authorization, "/usr/bin/pmset", 0, arguments, &output);
#pragma clang diagnostic pop

    if (output != NULL) {
        // EOF means pmset closed its output. The caller verifies the resulting power state.
        while (fgetc(output) != EOF) {}
        fclose(output);
    }
    return status;
}

bool IsClamshellChangeMessage(uint32_t messageType) {
    return messageType == kIOPMMessageClamshellStateChange;
}

// macOS does not expose a public API to lock the current user session.
static void (*ScreenLockFunction(void))(void) {
    static void *framework;
    if (framework == NULL) {
        framework = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login",
                           RTLD_LOCAL | RTLD_LAZY);
    }
    return framework == NULL ? NULL : dlsym(framework, "SACLockScreenImmediate");
}

bool CanLockScreen(void) {
    return ScreenLockFunction() != NULL;
}

void LockScreen(void) {
    void (*lock)(void) = ScreenLockFunction();
    if (lock != NULL) lock();
}
