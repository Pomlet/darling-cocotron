/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The part of the fullscreen decision that does not depend on the window system, shared by
// the backends (X11Fullscreen.h, WaylandFullscreen.h). Plain C, no dependencies, so host
// tests can include it.
#ifndef DARLING_FULLSCREEN_POLICY_H
#define DARLING_FULLSCREEN_POLICY_H

#include <stdbool.h>

// NSMainMenuWindowLevel (kCGMainMenuWindowLevel), the level of the menu bar.
#define DARLING_MAIN_MENU_WINDOW_LEVEL 24

// NSApplicationPresentationAutoHideMenuBar and NSApplicationPresentationHideMenuBar.
#define DARLING_PRESENTATION_HIDES_MENU_BAR ((1UL << 2) | (1UL << 3))

// Whether a window covering a monitor would cover the menu bar and the Dock on macOS: a window
// above the menu bar's level does, and so does any window while the application's presentation
// options hide the menu bar. A window at a lower level is drawn below both, however large it is.
static inline bool DarlingFullscreenCoversMenuBar(long level, unsigned long presentationOptions) {
    return (presentationOptions & DARLING_PRESENTATION_HIDES_MENU_BAR) != 0 ||
           level > DARLING_MAIN_MENU_WINDOW_LEVEL;
}

// A window is fullscreen when the application asked for it (the fullscreen style bit), or when
// it is an untitled window that covers a whole monitor, menu bar included: a borderless window
// of the size of a monitor above the menu bar is how games and media players do borderless
// fullscreen on macOS, and a window system has to be told because it cannot tell. A titled
// window is never promoted, so a maximised titled window is not fullscreen, and neither is a
// screen-sized window at the normal level, which macOS stacks among the application's other
// windows. A backend that cannot place a window at all (an override-redirect X11 window, a
// popup) reports it as not promotable through `titled`.
static inline bool DarlingFullscreenWanted(bool styleFullScreen, bool titled, bool coversMenuBar,
                                           bool coversMonitor) {
    if (styleFullScreen)
        return true;
    if (titled || !coversMenuBar)
        return false;
    return coversMonitor;
}

#endif
