// Copyright (C) 2026 Lubos Dolezel
//
// A context that -setView: moves between two views leaves each view showing
// what was last drawn into it: the drawable belongs to the view, not to the
// context. One context alternates between a left and a right view, drawing
// red into the left one and blue into the right one, as renderers that share
// one context between views do. The window shows a red left half and a blue
// right half for about 15 s; nsopenglcontext-setview-keeps-drawable.sh grabs
// it and checks both halves.
#import <Cocoa/Cocoa.h>
#import "test-argument-words.h"
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#include <stdio.h>

static NSOpenGLContext *g_ctx;
static NSView *g_views[2];
static int g_frames;

@interface Renderer : NSObject
@end

@implementation Renderer
- (void) drawNext: (NSTimer *) timer {
	int i = g_frames++ % 2;
	[g_ctx setView:g_views[i]];
	[g_ctx makeCurrentContext];
	glViewport(0, 0, 200, 300);
	glClearColor(i ? 0.0f : 1.0f, 0.0f, i ? 1.0f : 0.0f, 1.0f);
	glClear(GL_COLOR_BUFFER_BIT);
	[g_ctx flushBuffer];
	if (g_frames == 300)
		exit(0);
}
@end

int main(int argc, char **argv)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
		                                          styleMask:NSWindowStyleMaskTitled
		                                            backing:NSBackingStoreBuffered defer:NO];
		NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
		[w setContentView:content];
		for (int i = 0; i < 2; i++) {
			g_views[i] = [[NSView alloc] initWithFrame:NSMakeRect(200 * i, 0, 200, 300)];
			[content addSubview:g_views[i]];
		}
		[w makeKeyAndOrderFront:nil];

		NSOpenGLPixelFormatAttribute attrs[] = { NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, 0 };
		NSOpenGLPixelFormat *pf = [[NSOpenGLPixelFormat alloc] initWithAttributes:attrs];
		g_ctx = pf ? [[NSOpenGLContext alloc] initWithFormat:pf shareContext:nil] : nil;
		if (g_ctx == nil) { printf("SKIP\n"); return 0; }
		[NSTimer scheduledTimerWithTimeInterval:0.05 target:[Renderer new]
		                               selector:@selector(drawNext:) userInfo:nil repeats:YES];
		TestIgnoreArgumentWords();
		[NSApp run];
	}
	return 0;
}
