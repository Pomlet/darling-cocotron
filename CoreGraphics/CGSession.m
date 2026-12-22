/*
 This file is part of Darling.

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/
#include <CoreGraphics/CGSession.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <pwd.h>
#include <unistd.h>

// A process that can reach the window system runs in the session of the user who started it,
// on that user's display. Darling has one such session and no login window, so the session is
// on the console set 0 and its login is done.
CFDictionaryRef CGSessionCopyCurrentDictionary(void)
{
    if (!_CGSWindowSystemAvailable())
        return NULL;

    CFMutableDictionaryRef session = CFDictionaryCreateMutable(NULL, 5,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    uid_t uid = getuid();
    // A 32-bit unsigned value: stored wider, so that no user ID reads as negative.
    int64_t uidValue = uid;
    int32_t consoleSet = 0;

    CFNumberRef number = CFNumberCreate(NULL, kCFNumberSInt64Type, &uidValue);
    CFDictionarySetValue(session, kCGSessionUserIDKey, number);
    CFRelease(number);

    struct passwd *entry = getpwuid(uid);
    if (entry != NULL && entry->pw_name != NULL) {
        CFStringRef name = CFStringCreateWithCString(NULL, entry->pw_name, kCFStringEncodingUTF8);
        if (name != NULL) {
            CFDictionarySetValue(session, kCGSessionUserNameKey, name);
            CFRelease(name);
        }
    }

    number = CFNumberCreate(NULL, kCFNumberSInt32Type, &consoleSet);
    CFDictionarySetValue(session, kCGSessionConsoleSetKey, number);
    CFRelease(number);

    CFDictionarySetValue(session, kCGSessionOnConsoleKey, kCFBooleanTrue);
    CFDictionarySetValue(session, kCGSessionLoginDoneKey, kCFBooleanTrue);
    return session;
}
