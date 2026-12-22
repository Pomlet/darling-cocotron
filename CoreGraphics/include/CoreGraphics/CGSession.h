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
#ifndef CGSESSION_H
#define CGSESSION_H

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphicsExport.h>

CF_IMPLICIT_BRIDGING_ENABLED

// Keys of the window server session dictionary. The string values are the ones the macOS
// header defines (also used by SystemConfiguration's console user keys).
#define kCGSessionUserIDKey CFSTR("kCGSSessionUserIDKey")
#define kCGSessionUserNameKey CFSTR("kCGSSessionUserNameKey")
#define kCGSessionConsoleSetKey CFSTR("kCGSSessionConsoleSetKey")
#define kCGSessionOnConsoleKey CFSTR("kCGSSessionOnConsoleKey")
#define kCGSessionLoginDoneKey CFSTR("kCGSessionLoginDoneKey")

// The session of the caller, or NULL outside a window system session. The caller releases it.
COREGRAPHICS_EXPORT CFDictionaryRef _Nullable CGSessionCopyCurrentDictionary(void) CF_RETURNS_RETAINED;

CF_IMPLICIT_BRIDGING_DISABLED

#endif
