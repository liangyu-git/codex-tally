# Codex Tally interface

North star: Every token has a place. Make accumulated usage and cache behavior clear at a glance.

This is a native macOS menu bar utility, not a marketing dashboard. Keep the headline token total, time controls and stacked chart together. Costs are secondary and always identified as API-equivalent estimates. Unknown rates must never look like zero-cost usage.

- 400pt-wide anchored panel, preferred height 640pt, complete frame clamped to the active screen's visible bounds by PanelGeometry. Header and footer stay fixed; content scrolls on short displays.
- System fonts, tabular numeric values and bundled API-generated template glyphs. System light/dark backgrounds, a restrained tinted summary surface, and a glass app mark. Teal `#147D8C` for uncached input; light teal for cache; slate for output. Include visible text legends.
- Daily charts bucket by local calendar hour, weekly/monthly by local calendar day. Weeks start on Monday. A retained date anchor drives period changes; future periods are disabled.
- Use one stacked chart rather than extra cards, decorative rings or invented quota meters.
- Native segmented-control feedback, short numeric changes and a subtle first appearance. Respect Reduce Motion; no perpetual decorative animation.
- Missing source leads to source settings. Empty periods show zero with a clear explanation. Read errors retain the last successful data and show a notice. Partial cost estimates identify missing rates.

Process artifacts and local screenshots belong in ignored `.oil-ui/`, not in the shipped app or public repository.

The official CleanMyMac Menu reference informs anchoring beneath the menu bar, grouped glanceable information, and a stable settings footer. Its purple palette, brand marks, hardware monitors, and recommendation modules are not part of this product.
