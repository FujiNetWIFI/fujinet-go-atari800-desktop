/*
 * settings_test: every pane of the Settings window is laid out cleanly; what applies
 * at once does; the rest waits and is applied once when the window closes; an
 * address that is not one is not saved; and the controls still work when the
 * window is opened again.
 *
 * Copyright (C) 2026 Thomas Cherryhomes
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#import "SettingsWindow.h"
#import "settings/SettingsChecks.h"

#include <string.h>

static void test(BOOL window, NSString *config, NSString *data, NSString *folder)
{
    a800session_paths paths;
    memset(&paths, 0, sizeof paths);
    paths.config_dir = config.fileSystemRepresentation;
    paths.data_dir = data.fileSystemRepresentation;
    paths.fujinet_lib = "";
    a800session *session = a800session_new(&paths);
    check(session != NULL, @"a session");
    if (!session) return;

    __block int closes = 0, lives = 0, opened = 0;
    A800SettingsWindow *settings = [[A800SettingsWindow alloc] initWithSession:session];
    settings.onLive = ^{ lives++; };
    settings.onClosed = ^(int applied) { (void)applied; closes++; };
    settings.onControls = ^(BOOL open) { opened += open; };

    checkPanes(settings, window, folder, @"atari800");
    if (window) {
        [settings.window close];
        check(closes == 1 && settings.pending == 0, @"closed, with nothing to apply");

        [settings showPane:@"Video"];
        check(choose(settings.pane, @"Square pixels") && lives == 1 &&
              a800session_get_int(session, "aspect", 0) == 1, @"the aspect ratio applies at once");
        a800session_set_int(session, "smooth", 1);
        [settings refreshRows];
        check(toggle(settings.pane, @"Smooth scaling") && a800session_get_int(session, "smooth", 1) == 0,
              @"the pane followed the View menu");
        check(enterText(settings.pane, @"500") && a800session_get_int(session, "saturation", 0) == 100,
              @"a number stays in its range");
        check(settings.pending == 0, @"nothing waits for what applies at once");
        [settings showPane:@"Machine"];
        check(choose(settings.pane, @"PAL") && settings.pending == A800_APPLY_POWER &&
              a800session_get_int(session, "tv", 0) == 1, @"the machine waits");
        [settings.window close];
        check(closes == 2 && settings.pending == 0, @"closing applies what waited");

        [settings showPane:@"FujiNet"];
        check(toggle(settings.pane, @"Use external FujiNet") &&
              a800session_get_int(session, "fujinet_external", 0) == 1, @"the external FujiNet is stored");
        check(enterText(settings.pane, @"nonsense:") && strcmp(a800session_get_str(session, "fujinet_external_addr", ""),
                                                         "") == 0, @"an address that is not one is not saved");
        check(![settings mayClose], @"and keeps the window open");
        [settings.window endSheet:settings.window.attachedSheet];
        check(enterText(settings.pane, @"127.0.0.1:4000") &&
              strcmp(a800session_get_str(session, "fujinet_external_addr", ""), "127.0.0.1:4000") == 0 &&
              [settings mayClose], @"a good one is saved");

        [settings showPane:@"Input"];
        check(toggle(settings.pane, @"Open Controllers") && opened == 1, @"the Input pane's buttons work");
        [settings.window close];
        check(closes == 3, @"closed again");
    }
    a800session_free(session);
}

int main(int argc, const char *argv[])
{
    return settingsTestMain(argc, argv, test);
}
