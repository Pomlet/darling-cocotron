/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <AppKit/NSNibOutletConnector.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyValueCoding.h>
#import <Foundation/NSKeyValueObserving.h>
#import <objc/runtime.h>

@implementation NSNibOutletConnector

- (void) establishConnection {
    NSString *methodName = [NSString
            stringWithFormat: @"set%@%@:",
                              [[_label substringToIndex: 1] uppercaseString],
                              [_label substringFromIndex: 1]];
    SEL selector = NSSelectorFromString(methodName);

    if (selector != NULL) {
        if ([_source respondsToSelector: selector]) {
            [_source performSelector: selector withObject: _destination];
            return;
        }
    }

    if (_source != nil && _label != nil) {
        Class class = object_getClass(_source);
        Ivar ivar = class_getInstanceVariable(class, [_label UTF8String]);
        if (ivar == NULL) {
            NSString *ivarName = [@"_" stringByAppendingString: _label];
            ivar = class_getInstanceVariable(class, [ivarName UTF8String]);
        }

        // Observers of the outlet's key see a direct instance variable assignment too.
        if (ivar != NULL) {
            [_source willChangeValueForKey: _label];
            object_setIvar(_source, ivar, _destination);
            [_source didChangeValueForKey: _label];
            return;
        }

        // QUIRK: an outlet the source has no setter, instance variable or key for is logged and
        // skipped, and the nib keeps loading. Not documented. Evidence: public reports of the
        // "Failed to connect (outlet) outlet from (class) to (class): missing setter or instance
        // variable" console message on macOS (tier 4), e.g.
        // https://spy.macrumors.com/threads/failed-to-connect-outlet-or-action-to-nsviewcontroller-missing-setter-or-instance-variable.2314639
        // and https://lists.apple.com/archives/xcode-users/2015/Sep/msg00062.html
        // Test: tests/appkit-nib-outlet-missing-key.m
        NS_DURING
            [_source setValue: _destination forKey: _label];
        NS_HANDLER
            if (![[localException name] isEqualToString: NSUndefinedKeyException])
                [localException raise];
            NSLog(@"Failed to connect (%@) outlet from (%@) to (%@): missing setter or instance variable",
                  _label, _source, _destination);
        NS_ENDHANDLER
    }
}

@end
