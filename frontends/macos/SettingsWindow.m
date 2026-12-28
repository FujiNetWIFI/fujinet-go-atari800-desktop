/*
 * A800SettingsWindow -- see SettingsWindow.h.
 *
 * The panes come from a800session_pref's table, as in the other frontends, and
 * a ROMs pane with every slot follows Peripherals. The picture, the sound and
 * the ports apply at once; the machine (model, memory, ROMs, peripherals) is
 * applied together by one power cycle when the window closes, and the host's
 * options (FujiNet, sound, gamepads) by a session restart.
 *
 * Copyright (C) 2026 Thomas Cherryhomes
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#import "SettingsWindow.h"

#import "help/HelpWindow.h"

#include <stdio.h>

/* ---- the table ----------------------------------------------------------- */

static FujiPref rowPref(int i)
{
    static const FujiPrefType types[] = {
        [A800_PREF_BOOL] = FujiPrefBool, [A800_PREF_CHOICE] = FujiPrefChoice, [A800_PREF_INT] = FujiPrefInt,
        [A800_PREF_FILE] = FujiPrefFile, [A800_PREF_DIR] = FujiPrefFolder, [A800_PREF_TEXT] = FujiPrefText,
    };
    const a800_pref *p = a800session_pref(i);
    return (FujiPref){ p->key, p->page, p->group, p->label, p->help, types[p->type], p->applies };
}

static int rowEnabled(void *session, int i) { return a800session_pref_enabled(session, i); }
static const char *rowChoice(void *session, int i, int c) { return a800session_pref_choice(session, i, c); }
static int rowChoiceEnabled(void *session, int i, int c) { return a800session_pref_choice_enabled(session, i, c); }
static int rowGetChoice(void *session, int i) { return a800session_pref_get_choice(session, i); }
static void rowSetChoice(void *session, int i, int c) { a800session_pref_set_choice(session, i, c); }

static int rowGetInt(void *session, int i)
{
    const a800_pref *p = a800session_pref(i);
    return a800session_get_int(session, p->key, p->def);
}

static void rowSetInt(void *session, int i, int value)
{
    a800session_set_int(session, a800session_pref(i)->key, value);
}

static void rowRange(void *session, int i, int *min, int *max, int *step)
{
    (void)session;
    const a800_pref *p = a800session_pref(i);
    *min = p->min;
    *max = p->max;
    *step = p->step;
}

static void rowGetText(void *session, int i, char *text, int size)
{
    const a800_pref *p = a800session_pref(i);
    snprintf(text, (size_t)size, "%s", p->type == A800_PREF_TEXT ? a800session_pref_get_text(session, i)
                                                          : a800session_get_str(session, p->key, ""));
}

static int rowSetText(void *session, int i, const char *text, char *why, int size)
{
    const a800_pref *p = a800session_pref(i);
    if (p->type == A800_PREF_TEXT) return a800session_pref_set_text(session, i, text, why, size);
    a800session_set_str(session, p->key, text);
    return 0;
}

static int rowApply(void *session) { return a800session_apply_settings(session); }
static void rowFlush(void *session) { a800session_settings_flush(session); }

static const FujiSettingsRows rows = {
    a800session_pref_count, rowPref, rowEnabled, rowChoice, rowChoiceEnabled, rowGetChoice, rowSetChoice,
    rowGetInt, rowSetInt, rowRange, rowGetText, rowSetText, a800session_pref_placeholder, rowApply, rowFlush,
};

FUJI_SETTINGS_STORE(store, a800session);
FUJI_SETTINGS_PADS(pads, a800session);

@implementation A800SettingsWindow {
    a800session *_session;
    NSMutableArray<NSTextField *> *_slots;
}

+ (NSArray<NSString *> *)paneNames
{
    NSMutableArray<NSString *> *names = [FujiSettingsPages(&rows) mutableCopy];
    [names insertObject:@"ROMs" atIndex:[names indexOfObject:@"Peripherals"] + 1];
    return names;
}

- (instancetype)initWithSession:(a800session *)session
{
    self = [super initWithSession:session store:&store pads:&pads rows:&rows];
    if (!self) return nil;
    _session = session;
    return self;
}

- (NSButton *)helpButton { return A800HelpButton(nil); }
- (void)setHelpContext:(NSString *)context { A800SetHelpContext(self.window, context); }

- (void)resetBindings
{
    a800session_bindings_reset(_session);
    for (int pad = 0; pad < a800session_gamepad_count(_session); pad++)
        a800session_gamepad_assign(_session, pad, -1);
}

- (void)endPane:(NSString *)name into:(FujiSettingsForm *)form
{
    if ([name isEqual:@"Machine"]) {
        [form beginGroup];
        [form addNote:@"The machine applies when this window closes: the Atari power-cycles once."];
    } else if ([name isEqual:@"Input"]) {
        [form addHeading:@"Gamepads"];
        [self addPref:@"enable_gamepad" into:form];
        [form addNote:@"Restarts the session when this window closes."];
        [self addPads:@[ @"Automatic", @"Port 1", @"Port 2", @"Port 3", @"Port 4" ]
                label:@"Plays on" into:form];
        [form addNote:@"Applies at once."];
        [form beginGroup];
        [self addControlsInto:form];
    } else if ([name isEqual:@"ROMs"]) {
        [self addSlotsInto:form];
    }
}

/* ---- ROMs ---------------------------------------------------------------- */

- (void)addSlotsInto:(FujiSettingsForm *)form
{
    form.wide = YES;
    [form addWideNote:[NSString stringWithFormat:
        @"The built-in AltirraOS and Altirra BASIC run everything without these. Machine \u25b8 Import "
        @"System ROMs recognises Atari's own ROMs and MAME's sets; a peripheral's ROM goes in its slot "
        @"here. Kept in %s.", a800session_roms_path(_session)]];
    _slots = [NSMutableArray array];
    const int count = a800session_rom_slot_count();
    /* a group's slots together, the custom ones after Atari's own */
    NSMutableOrderedSet<NSString *> *groups = [NSMutableOrderedSet orderedSet];
    for (int i = 0; i < count; i++) {
        [groups addObject:@(a800session_rom_slot(i)->group)];
        [_slots addObject:[NSTextField labelWithString:@""]];
    }
    for (NSString *group in groups) {
        [form addHeading:group];
        for (int i = 0; i < count; i++) {
            const a800_rom_slot *slot = a800session_rom_slot(i);
            if (![group isEqual:@(slot->group)]) continue;
            NSButton *import = [NSButton buttonWithTitle:@"Import\u2026" target:self
                                                  action:@selector(importSlot:)];
            import.tag = i;
            import.toolTip = [NSString stringWithFormat:@"%u bytes", (unsigned)slot->size];
            _slots[(NSUInteger)i] = [form addSlot:@(slot->name) buttons:@[ import ]];
        }
    }
}

- (void)refreshRows
{
    [super refreshRows];
    for (NSUInteger i = 0; i < _slots.count; i++)
        _slots[i].stringValue = a800session_rom_available(_session, (int)i) ? @"Imported"
                                                                            : @"Not imported";
}

- (void)importSlot:(NSButton *)sender
{
    const int slot = (int)sender.tag;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.message = [NSString stringWithFormat:@"Import %s", a800session_rom_slot(slot)->name];
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response != NSModalResponseOK || !panel.URL) return;
        char text[512] = "";
        if (a800session_rom_import(self->_session, panel.URL.fileSystemRepresentation, slot,
                                   text, sizeof text) > 0) {
            /* what needs it can be chosen now */
            if (self.pending < A800_APPLY_POWER) self.pending = A800_APPLY_POWER;
        } else {
            NSAlert *alert = [[NSAlert alloc] init];
            alert.messageText = @"Nothing Imported";
            alert.informativeText = [NSString stringWithUTF8String:text] ?: @"";
            [alert runModal];
        }
        [self refreshRows];
    }];
}
@end
