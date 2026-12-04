# Aniswift, design and platform sweep

Read from source against the iOS reference, the SwiftUI review rules, the accessibility method and the heuristic set. Nothing was seen on a device or simulator.

## Anti-Pattern Verdict

Clean. No confirmshaming, prechecked consent, fabricated urgency, streaks or engagement bait.

## Priority Issues

### Major

**Nothing blocks a task or breaks a rule beyond what is already recorded**

- **What happens:** The earlier full-app review (`evaluation-aniswift-full-ui.md`) holds the open majors and its fixes are in the code. This pass found nothing new at that level.
- **Why it matters:** The remaining items are polish and one judgement, below.
- **Breaks:** Nothing.
- **Change:** None.

### Minor

**Glass sits behind reading content on the Profile (a judgement, left as chosen)**

- **What happens:** `ledgerHeroPanel` draws tinted glass behind the Statistics panel, which holds a disclosure, a segmented picker (glass itself), five count rows and a footnote. `DESIGN.md` keeps glass for floating controls and leaves reading surfaces flat.
- **Why it matters:** Glass samples what is behind it; on the black canvas that is only the tint, and the picker sits on glass.
- **Breaks:** Aesthetic and minimalist design; glass on glass.
- **Change:** Only if the panel reads busy on a device: give it the flat grouped surface and keep glass for the identity card. The owner asked for glass on both, so it stays.

**The score counter's buttons were 36 points wide**

- **What happens:** Both steppers in the score sheet set `.frame(width: 36, height: 44)` (`TitleScreen.swift`, `counter`).
- **Why it matters:** A narrower-than-44 target beside a 60-point read-out is the one place on the sheet that is easy to miss.
- **Breaks:** Touch target minimum.
- **Change:** 44 by 44. Done.

**One empty state skipped the shared wrapper**

- **What happens:** The custom list page built `ContentUnavailableView` directly (`AniswiftApp.swift`), where every other page goes through `LedgerEmpty`.
- **Why it matters:** The same condition gets different spacing and no room for an action.
- **Breaks:** Consistency and standards.
- **Change:** Route it through `LedgerEmpty`. Done.

**Success and failure haptics use the UIKit generator**

- **What happens:** `Haptics.success()` and `.error()` call `UINotificationFeedbackGenerator` (`AniswiftApp.swift`); every other haptic is `.sensoryFeedback`.
- **Why it matters:** Two mechanisms for one job, and the UIKit one cannot be driven by state.
- **Breaks:** Modern API use.
- **Change:** Fire `.sensoryFeedback(.success/.error, trigger:)` from the save and failure state. Open: it touches four call sites that cannot be tried here.

**Fixed-size glyphs on the close buttons**

- **What happens:** The poster and trailer close buttons use `.font(.system(size: 17))` inside a 44-point circle.
- **Why it matters:** The glyph does not scale with Dynamic Type; the circle does not need to.
- **Breaks:** Text scaling.
- **Change:** None needed. The target is fixed on purpose and the glyph is decorative beside its label.

### Cosmetic

**First loads on a few pages are bare spinners**

- **What happens:** The Profile, a friend's profile, the character and person pages and the AniList mirror show `ProgressView("Loading …")` where lists and Discover show skeletons.
- **Why it matters:** A page assembles itself around a spinner instead of holding its shape.
- **Breaks:** Visibility of system status; consistency.
- **Change:** Give each a skeleton shaped like its first card. Open: a real feature, not a fix.

## Positive Findings

- Glass is on floating controls and cards only: chips, the Undo bar, status buttons and the hero card, never behind list rows, and the filter groups stay flat so the glass chips inside them are not glass on glass.
- Every adaptive colour is a semantic token with a light and a dark value; nothing is a hard-coded hex in a view.
- Native structure throughout: `List` with `.swipeActions`, `.searchable`, system sheets with detents, `DisclosureGroup`, `ContentUnavailableView`, the system segmented picker.
- Motion is short, skipped under Reduce Motion, and numbers now change with `.numericText()`.
- Touch targets are 44 points almost everywhere, with an Undo bar and a named VoiceOver action for the poster zoom.
