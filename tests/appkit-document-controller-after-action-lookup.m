/*
 * Pomlet.
 *
 * Looking up an action's target (as menu validation does during launch) does
 * not create the shared document controller, so an application that makes its
 * own NSDocumentController subclass afterwards, as Word does, still gets that
 * subclass as the shared controller. Once it exists, the controller is still
 * the last target for actions it implements.
 *
 * Usage: appkit-document-controller-after-action-lookup
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

@interface LateController : NSDocumentController
- (void)lateControllerAction:(id)sender;
@end

@implementation LateController
- (void)lateControllerAction:(id)sender
{
}
@end

int main(void)
{
	setvbuf(stdout, NULL, _IOLBF, 0);
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	NSApplication *app = [NSApplication sharedApplication];

	expect([app targetForAction: @selector(lateControllerAction:)] == nil,
		   "no target before any document controller exists");

	LateController *late = [[LateController alloc] init];
	expect([NSDocumentController sharedDocumentController] == late,
		   "a subclass made after the lookup becomes the shared controller");
	expect([app targetForAction: @selector(lateControllerAction:)] == late,
		   "the shared controller is then a target for its actions");

	[late release];
	[pool drain];
	return failures ? 1 : 0;
}
