/*
 * FujiSettingsTable -- Settings panes made from the session's own table of
 * settings: a pane for each page, a heading for each group, a row for each
 * setting. The same file in every FujiNet Go desktop app that has such a table.
 *
 * What applies at once does. The rest waits, and is applied together when the
 * window closes. Rows follow each other as they change.
 *
 * Copyright (C) 2026 Thomas Cherryhomes
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#pragma once

#import "SettingsPanes.h"

typedef enum {
    FujiPrefBool, FujiPrefChoice, FujiPrefInt, FujiPrefFile, FujiPrefFolder, FujiPrefText,
} FujiPrefType;

typedef struct {
    const char *key, *page, *group, *label, *help;      /* help may be NULL */
    FujiPrefType type;
    int applies;                    /* 0: at once; more is heavier */
} FujiPref;

/* The session's calls. place is a row's place in the table. */
typedef struct {
    int (*count)(void);
    FujiPref (*pref)(int place);
    int (*enabled)(void *session, int place);
    const char *(*choice)(void *session, int place, int item);     /* NULL after the last */
    int (*choiceEnabled)(void *session, int place, int item);
    int (*getChoice)(void *session, int place);
    void (*setChoice)(void *session, int place, int item);
    int (*getInt)(void *session, int place);                    /* a Bool's too */
    void (*setInt)(void *session, int place, int value);
    void (*range)(void *session, int place, int *min, int *max, int *step);
    void (*getText)(void *session, int place, char *text, int size);    /* a file's too */
    int (*setText)(void *session, int place, const char *text, char *why, int size); /* 0: taken */
    const char *(*placeholder)(int place);
    int (*apply)(void *session);    /* returns what it took */
    void (*flush)(void *session);
} FujiSettingsRows;

/* The table's pages, in order. */
NSArray<NSString *> *FujiSettingsPages(const FujiSettingsRows *rows);

@interface FujiSettingsTable : FujiSettingsPanes

/* Something that applies at once changed. */
@property (nonatomic, copy) void (^onLive)(void);
/* The window closed; applied is what apply returned, or 0. */
@property (nonatomic, copy) void (^onClosed)(int applied);

/* ---- for the subclass ---- */

- (instancetype)initWithSession:(void *)session store:(const FujiSettingsStore *)store
                           pads:(const FujiSettingsPads *)pads
                           rows:(const FujiSettingsRows *)rows;
/* The heaviest change that waits. An import raises it. */
@property (nonatomic) int pending;
/* To override: rows of the app's own before and after a pane's. */
- (void)beginPane:(NSString *)name into:(FujiSettingsForm *)form;
- (void)endPane:(NSString *)name into:(FujiSettingsForm *)form;
/* One of the table's, on another pane too. */
- (void)addPref:(NSString *)key into:(FujiSettingsForm *)form;
/* A row was changed by hand; call super. */
- (void)changed:(NSString *)key applies:(int)applies;
/* Every row again, from the store. */
- (void)refreshRows;
@end
