// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2024-2025 TUTODECODE Association <contact@tutodecode.org>
import 'package:flutter/widgets.dart';
import 'package:heroicons_flutter/heroicons_flutter.dart';

/// Heroicons (MIT, Tailwind Labs) used across TUTODECODE apps.
///
/// Rules: outline for navigation and actions, solid or mini for active
/// states and badges. Always pair an important action icon with a label.
abstract class TdcIcons {
  // Navigation (outline / active solid)
  static const home = HeroiconsOutline.home;
  static const homeActive = HeroiconsSolid.home;
  static const search = HeroiconsOutline.magnifyingGlass;
  static const chat = HeroiconsOutline.chatBubbleLeftRight;
  static const chatActive = HeroiconsSolid.chatBubbleLeftRight;
  static const ghostLink = HeroiconsOutline.link;
  static const ghostLinkActive = HeroiconsSolid.link;
  static const settings = HeroiconsOutline.cog6Tooth;
  static const settingsActive = HeroiconsSolid.cog6Tooth;

  // Actions (outline)
  static const copy = HeroiconsOutline.clipboardDocument;
  static const retry = HeroiconsOutline.arrowPath;
  static const undo = HeroiconsOutline.arrowUturnLeft;
  static const close = HeroiconsOutline.xMark;
  static const download = HeroiconsOutline.arrowDownTray;
  static const reportBug = HeroiconsOutline.bugAnt;
  static const verify = HeroiconsOutline.shieldCheck;

  // States and badges (mini)
  static const done = HeroiconsMini.check;
  static const success = HeroiconsMini.checkCircle;
  static const info = HeroiconsMini.informationCircle;
  static const warning = HeroiconsMini.exclamationTriangle;
  static const online = HeroiconsMini.wifi;
  static const offline = HeroiconsMini.signalSlash;
  static const localAi = HeroiconsMini.cpuChip;

  /// Picks the active (solid) variant when [active] is true.
  static IconData nav(IconData outline, IconData solid,
          {required bool active}) =>
      active ? solid : outline;
}
