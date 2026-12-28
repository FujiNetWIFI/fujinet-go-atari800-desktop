/*
 * See SettingsTable.h.
 *
 * Copyright (C) 2026 Thomas Cherryhomes
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#import "SettingsTable.h"

#include <string.h>

static NSString *str(const char *text)
{
    return (text ? [NSString stringWithUTF8String:text] : nil) ?: @"";
}

NSArray<NSString *> *FujiSettingsPages(const FujiSettingsRows *rows)
{
    NSMutableArray<NSString *> *pages = [NSMutableArray array];
    for (int i = 0; i < rows->count(); i++) {
        NSString *page = str(rows->pref(i).page);
        if (![pages containsObject:page]) [pages addObject:page];
    }
    return pages;
}

/* One row's control. Its tag is the row's place in the table. */
@interface FujiSettingsRow : NSObject
@property (nonatomic) int place;
@property (nonatomic) FujiPrefType type;
@property (nonatomic) NSControl *control;       /* a file's Choose button */
@property (nonatomic) NSControl *second;        /* a number's arrows, a file's Clear button */
@property (nonatomic) NSTextField *name;        /* a file's */
@property (nonatomic, copy) NSArray<NSString *> *titles;
@property (nonatomic) BOOL refused;             /* the text in it was not taken */
@end
@implementation FujiSettingsRow
@end

@implementation FujiSettingsTable {
    void *_session;
    const FujiSettingsRows *_rows;
    NSMutableArray<FujiSettingsRow *> *_controls;
}

- (instancetype)initWithSession:(void *)session store:(const FujiSettingsStore *)store
                           pads:(const FujiSettingsPads *)pads
                           rows:(const FujiSettingsRows *)rows
{
    self = [super initWithSession:session store:store pads:pads];
    if (!self) return nil;
    _session = session;
    _rows = rows;
    return self;
}

- (void)beginPane:(NSString *)name into:(FujiSettingsForm *)form { (void)name; (void)form; }
- (void)endPane:(NSString *)name into:(FujiSettingsForm *)form { (void)name; (void)form; }

/* ---- a row changed ------------------------------------------------------- */

- (void)changed:(NSString *)key applies:(int)applies
{
    (void)key;
    if (applies > _pending) _pending = applies;
    /* something heavier waits: applying now would do that in mid-edit */
    if (_pending == 0) _rows->apply(_session);
    if (applies == 0 && _onLive) _onLive();
    [self refreshRows];
}

- (void)changedPlace:(NSInteger)place
{
    const FujiPref pref = _rows->pref((int)place);
    [self changed:str(pref.key) applies:pref.applies];
}

- (void)rowToggled:(NSButton *)sender
{
    _rows->setInt(_session, (int)sender.tag, sender.state == NSControlStateValueOn);
    [self changedPlace:sender.tag];
}

- (void)rowPicked:(NSPopUpButton *)sender
{
    const int c = (int)sender.indexOfSelectedItem, i = (int)sender.tag;
    if (c >= 0 && _rows->choiceEnabled(_session, i, c)) {
        _rows->setChoice(_session, i, c);
        [self changedPlace:i];
    } else {
        [self refreshRows];
    }
}

/* The field, on Return or on leaving it; its arrows; or a slider. */
- (void)rowNumbered:(NSControl *)sender
{
    const int i = (int)sender.tag;
    int min = 0, max = 0, step = 1;
    _rows->range(_session, i, &min, &max, &step);
    int value = sender.intValue;
    if (value < min) value = min;
    if (value > max) value = max;
    if (value == _rows->getInt(_session, i)) {
        [self refreshRows];
        return;
    }
    _rows->setInt(_session, i, value);
    [self changedPlace:i];
}

- (void)chooseFile:(NSButton *)sender
{
    const int i = (int)sender.tag;
    const FujiPref pref = _rows->pref(i);
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.message = str(pref.label);
    panel.canChooseDirectories = pref.type == FujiPrefFolder;
    panel.canChooseFiles = pref.type != FujiPrefFolder;
    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response != NSModalResponseOK || !panel.URL) return;
        self->_rows->setText(self->_session, i, panel.URL.fileSystemRepresentation, NULL, 0);
        [self changedPlace:i];
    }];
}

- (void)clearFile:(NSButton *)sender
{
    _rows->setText(_session, (int)sender.tag, "", NULL, 0);
    [self changedPlace:sender.tag];
}

/* Valid text is saved; anything else is shown in red and not saved. Returns
 * why not, or nil. */
- (NSString *)takeText:(FujiSettingsRow *)row
{
    NSTextField *field = (NSTextField *)row.control;
    NSString *text = [field.stringValue stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    char had[512] = "", why[256] = "";
    _rows->getText(_session, row.place, had, sizeof had);
    row.refused = NO;
    if (![text isEqual:str(had)]) {
        if (_rows->setText(_session, row.place, text.UTF8String, why, sizeof why) != 0) {
            row.refused = YES;
            field.textColor = NSColor.systemRedColor;
            return why[0] ? str(why) : @"That cannot be used.";
        }
        [self changedPlace:row.place];
    }
    field.textColor = NSColor.controlTextColor;
    return nil;
}

- (void)rowTyped:(NSTextField *)sender
{
    for (FujiSettingsRow *row in _controls)
        if (row.control == sender) {
            [self takeText:row];
            return;
        }
}

- (BOOL)mayClose
{
    for (FujiSettingsRow *row in _controls) {
        if (row.type != FujiPrefText || !row.control.enabled) continue;
        NSString *why = [self takeText:row];
        if (!why) continue;
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = [NSString stringWithFormat:@"Check \"%@\"", str(_rows->pref(row.place).label)];
        alert.informativeText = why;
        [alert beginSheetModalForWindow:self.window completionHandler:nil];
        return NO;
    }
    return [super mayClose];
}

- (void)closed
{
    _rows->flush(_session);
    const int applied = _pending > 0 ? _rows->apply(_session) : 0;
    _pending = 0;
    [super closed];
    if (_onClosed) _onClosed(applied);
}

/* ---- from the store ------------------------------------------------------ */

- (void)refreshChoices:(FujiSettingsRow *)row
{
    NSPopUpButton *popup = (NSPopUpButton *)row.control;
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    const char *name;
    for (int c = 0; (name = _rows->choice(_session, row.place, c)) != NULL; c++)
        [titles addObject:_rows->choiceEnabled(_session, row.place, c) ? str(name)
            : [str(name) stringByAppendingString:@" (not available)"]];
    if (![titles isEqual:row.titles]) {
        [popup removeAllItems];
        for (int c = 0; c < (int)titles.count; c++)
            /* to the menu, which keeps two of the same name */
            [popup.menu addItemWithTitle:titles[(NSUInteger)c] action:nil keyEquivalent:@""].enabled =
                _rows->choiceEnabled(_session, row.place, c) != 0;
        row.titles = titles;
    }
    const int sel = _rows->getChoice(_session, row.place);
    [popup selectItemAtIndex:sel >= 0 && sel < popup.numberOfItems ? sel : 0];
}

- (void)refreshRows
{
    char text[1024];
    for (FujiSettingsRow *row in _controls) {
        const int i = row.place;
        row.control.enabled = row.second.enabled = _rows->enabled(_session, i) != 0;
        switch (row.type) {
        case FujiPrefBool:
            ((NSButton *)row.control).state = _rows->getInt(_session, i) ? NSControlStateValueOn
                                                                         : NSControlStateValueOff;
            break;
        case FujiPrefChoice:
            [self refreshChoices:row];
            break;
        case FujiPrefInt: {
            int min = 0, max = 0, step = 1;
            _rows->range(_session, i, &min, &max, &step);
            NSStepper *arrows = (NSStepper *)row.second;
            arrows.minValue = min;
            arrows.maxValue = max;
            arrows.increment = step > 0 ? step : 1;
            arrows.intValue = row.control.intValue = _rows->getInt(_session, i);
            break;
        }
        case FujiPrefText:
            if (row.refused || ((NSTextField *)row.control).currentEditor) break;
            text[0] = '\0';
            _rows->getText(_session, i, text, sizeof text);
            row.control.stringValue = str(text);
            break;
        default:
            text[0] = '\0';
            _rows->getText(_session, i, text, sizeof text);
            row.name.stringValue = text[0] ? str(text).lastPathComponent : @"None";
            row.name.toolTip = text[0] ? str(text) : nil;
            row.second.enabled = row.second.enabled && text[0];
            break;
        }
    }
}

- (void)panesBuilt
{
    [super panesBuilt];
    [self refreshRows];
}

/* ---- the panes ----------------------------------------------------------- */

- (void)addPlace:(int)i into:(FujiSettingsForm *)form
{
    const FujiPref pref = _rows->pref(i);
    NSString *label = str(pref.label);
    FujiSettingsRow *row = [[FujiSettingsRow alloc] init];
    row.place = i;
    row.type = pref.type;
    switch (pref.type) {
    case FujiPrefBool:
        row.control = FujiSettingsCheckBox(label, NO, self, @selector(rowToggled:));
        [form addLabel:nil control:row.control];
        break;
    case FujiPrefChoice: {
        NSPopUpButton *popup = FujiSettingsPopUp(@[], 0, self, @selector(rowPicked:));
        popup.autoenablesItems = NO;
        row.control = popup;
        [form addLabel:label control:popup];
        break;
    }
    case FujiPrefInt: {
        int min = 0, max = 0, step = 1;
        _rows->range(_session, i, &min, &max, &step);
        if (min == 0 && max == 100) {       /* the volume */
            row.control = FujiSettingsSlider(0, self, @selector(rowNumbered:));
            [form addLabel:label control:row.control];
            break;
        }
        NSTextField *field;
        NSStepper *arrows;
        [form addLabel:label control:FujiSettingsNumber(i, self, @selector(rowNumbered:),
                                                        &field, &arrows)];
        row.control = field;
        row.second = arrows;
        break;
    }
    case FujiPrefText:
        row.control = FujiSettingsField(@"", str(_rows->placeholder(i)), self, @selector(rowTyped:));
        [form addLabel:label control:row.control];
        break;
    default: {
        NSButton *pick = [NSButton buttonWithTitle:@"Choose\u2026" target:self action:@selector(chooseFile:)];
        NSButton *clear = [NSButton buttonWithTitle:@"Clear" target:self action:@selector(clearFile:)];
        row.name = [form addFile:label buttons:@[ pick, clear ]];
        row.control = pick;
        row.second = clear;
        break;
    }
    }
    row.control.tag = row.second.tag = i;
    [_controls addObject:row];
    if (pref.help) [form addNote:str(pref.help)];
}

- (void)addPref:(NSString *)key into:(FujiSettingsForm *)form
{
    for (int i = 0; i < _rows->count(); i++)
        if ([str(_rows->pref(i).key) isEqual:key]) {
            [self addPlace:i into:form];
            return;
        }
}

- (NSView *)buildPane:(NSString *)name
{
    if (!_controls || [name isEqual:[self.class paneNames].firstObject])
        _controls = [NSMutableArray array];     /* the panes are built again */
    NSMutableOrderedSet<NSString *> *groups = [NSMutableOrderedSet orderedSet];
    for (int i = 0; i < _rows->count(); i++)
        if ([str(_rows->pref(i).page) isEqual:name]) [groups addObject:str(_rows->pref(i).group)];

    FujiSettingsForm *form = [self form];
    [self beginPane:name into:form];
    NSString *group = nil;
    for (int i = 0; i < _rows->count(); i++) {
        const FujiPref pref = _rows->pref(i);
        if (![str(pref.page) isEqual:name]) continue;
        /* no heading that only says what the window's title does */
        if (![str(pref.group) isEqual:group]) {
            group = str(pref.group);
            if (groups.count > 1 && ![group isEqual:name]) [form addHeading:group];
            else [form beginGroup];
        }
        [self addPlace:i into:form];
    }
    [self endPane:name into:form];
    return form;
}
@end
