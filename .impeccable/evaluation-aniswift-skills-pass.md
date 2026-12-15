# Aniswift, skills pass after the profile and friend-list work

Read from source against the SwiftUI review rules, the iOS design reference, the heuristic set and the
accessibility floor. Nothing was seen on a device or simulator.

## Anti-Pattern Verdict

Clean. No confirmshaming, prechecked consent, fabricated urgency, streak mechanics or engagement bait.

## Priority Issues

### Major

None found in this pass. The majors recorded in `evaluation-aniswift-full-ui.md` are fixed in the code: the
studio and producer pages carry the sort menu, the AniList rows are links, the catalog request line is out of
the empty state, `ShowAllButton` has its 44-point frame, and every row presses through `LedgerTileButtonStyle`.

### Minor

**A friend's list said "No matches" while its pages were still arriving**

- **What happens:** the search added to a friend's list drew `noMatches` as soon as the loaded rows held no
  match, even while `nextPage` was still set and the next batch was in flight.
- **Why it matters:** a reader searching for a title on page four was told the list had nothing, then found it
  a moment later.
- **Breaks:** Visibility of system status.
- **Change:** the empty state waits for the last page (`nextPage == nil`). Fixed in `AniswiftApp.swift`.

**The design record described glass the app no longer draws**

- **What happens:** `DESIGN.md` and the doc comments on `ledgerPanel` and `ledgerHeroPanel` described native
  glass on iOS 26 with a material fallback, while the code draws flat fills (`Palette.panelTint`,
  `Palette.heroTint`) since the flat-surface pass.
- **Why it matters:** the record a design decision is checked against disagreed with the app, and a future
  edit would have restored the glass the owner asked out.
- **Breaks:** Consistency and standards.
- **Change:** the comments and the Components section describe flat cards and keep glass to floating controls.
  Fixed in `AniswiftApp.swift` and `docs/DESIGN.md`.

### Cosmetic — all fixed in the follow-up pass

- **First loads on the profile pages were bare spinners.** Both profile pages now draw `ProfileSkeleton`, the
  identity card and statistics panel held as quiet blocks, until their first totals land. Fixed in
  `AniswiftApp.swift`.
- **Haptics used the UIKit generator.** `Haptics.success()` / `.error()` are gone: `Store.succeeded()` and
  `Store.failed()` bump signals, and the root attaches `.sensoryFeedback(.success/.error)` to them — the one
  mechanism the rest of the app uses. Fixed in `Store.swift` and `AniswiftApp.swift`.
- **`ledgerGlassGroup` wrapped the Profile's flat hero panels.** With both cards flat the container did nothing,
  so it was removed with its modifier. Fixed in `AniswiftApp.swift` and the docs.
- **Large titles:** checked and already in place — the five tabs and the AniList mirror set
  `.navigationBarTitleDisplayMode(.large)` (inline only at accessibility text sizes); pushed pages stay inline.
  No change.

## Positive Findings

- The friend's list rows draw the friend's score as a star and a number with a "Rated 9 out of ten" label,
  matching the reader's own rating row, and no longer bury it in the status caption.
- A profile publishes its totals the moment the statistics land; favorites and the friends rail no longer hold
  the page's numbers back.
- Search on a friend's list opens every status group and hides the empty ones, with Clear Search as the way
  out.
- Reduce Motion is honoured in every custom animation, and touch targets are 44 points throughout.
