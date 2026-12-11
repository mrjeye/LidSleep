#include "Administrator.h"
#include <stdio.h>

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
