/*
 Copyright (C) 2026 Lubos Dolezel
 Darling is free software under the GNU GPL version 3 or later.
*/
// CGSessionCopyCurrentDictionary and the per-thread default connection.
// With a window system: the session dictionary has the documented keys with their documented
// types and the user of the session is the caller's.
// CGSDefaultConnectionForThread is the main connection on the main thread and on others
// (QUIRK test, see CGSDefaultConnectionForThread). With the argument "denied", connections
// are denied first, which the documentation's "window server is disabled" case covers: the
// copy is NULL.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CGSServerSPI.h>
#include <pthread.h>
#include <pwd.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

extern CGError CGSSetDenyWindowServerConnections(Boolean deny);

static int failures;

static void check(const char *name, int ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failures++;
}

static void *threadConnection(void *result)
{
    *(CGSConnectionID *) result = CGSDefaultConnectionForThread();
    return NULL;
}

int main(int argc, char **argv)
{
    if (argc > 1 && strcmp(argv[1], "denied") == 0) {
        check("deny connections", CGSSetDenyWindowServerConnections(true) == kCGErrorSuccess);
        check("no session without the window server", CGSessionCopyCurrentDictionary() == NULL);
        return failures != 0;
    }

    CGSConnectionID main = CGSMainConnectionID();
    if (main == 0) {
        printf("SKIP: no window system connection\n");
        return 0;
    }

    check("default connection of the main thread", CGSDefaultConnectionForThread() == main);
    CGSConnectionID other = 0;
    pthread_t thread;
    pthread_create(&thread, NULL, threadConnection, &other);
    pthread_join(thread, NULL);
    check("default connection of another thread", other == main);

    CFDictionaryRef session = CGSessionCopyCurrentDictionary();
    check("session dictionary", session != NULL && CFGetTypeID(session) == CFDictionaryGetTypeID());
    if (session == NULL)
        return 1;

    CFNumberRef uid = CFDictionaryGetValue(session, kCGSessionUserIDKey);
    int64_t uidValue = -1;
    check("user ID is a number", uid != NULL && CFGetTypeID(uid) == CFNumberGetTypeID());
    check("user ID is the caller's", uid != NULL && CFNumberGetValue(uid, kCFNumberSInt64Type, &uidValue) && uidValue == (int64_t) getuid());

    CFStringRef name = CFDictionaryGetValue(session, kCGSessionUserNameKey);
    struct passwd *entry = getpwuid(getuid());
    char nameValue[256] = "";
    check("user name is a string", name != NULL && CFGetTypeID(name) == CFStringGetTypeID());
    check("user name is the caller's", name != NULL && entry != NULL
        && CFStringGetCString(name, nameValue, sizeof(nameValue), kCFStringEncodingUTF8)
        && strcmp(nameValue, entry->pw_name) == 0);

    CFNumberRef consoleSet = CFDictionaryGetValue(session, kCGSessionConsoleSetKey);
    check("console set is a number", consoleSet != NULL && CFGetTypeID(consoleSet) == CFNumberGetTypeID());
    CFBooleanRef onConsole = CFDictionaryGetValue(session, kCGSessionOnConsoleKey);
    check("on console is a boolean", onConsole != NULL && CFGetTypeID(onConsole) == CFBooleanGetTypeID());
    CFBooleanRef loginDone = CFDictionaryGetValue(session, kCGSessionLoginDoneKey);
    check("login is done", loginDone == kCFBooleanTrue);

    check("key strings", CFEqual(kCGSessionUserIDKey, CFSTR("kCGSSessionUserIDKey"))
        && CFEqual(kCGSessionLoginDoneKey, CFSTR("kCGSessionLoginDoneKey")));

    CFRelease(session);
    return failures != 0;
}
