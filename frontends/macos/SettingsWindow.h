/*
 * A800SettingsWindow -- the Settings window: Machine, Peripherals, ROMs, Video,
 * Audio, Input and FujiNet. A toolbar picks the pane, and the window is as tall as it.
 * SettingsWindow.m says when each setting applies; the panes are made from
 * a800session_pref's table.
 *
 * Copyright (C) 2026 Thomas Cherryhomes
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#pragma once

#import "settings/SettingsTable.h"

#include "a800session.h"

@interface A800SettingsWindow : FujiSettingsTable
- (instancetype)initWithSession:(a800session *)session;
@end
