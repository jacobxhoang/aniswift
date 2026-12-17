# Aniswift, the current evaluation

Method: read of the source against `PRODUCT.md`, `DESIGN.md` and `ARCHITECTURE.md`, with each live
data source checked. Nothing was seen on a device or simulator.

This file replaces the fourteen per-pass reports the earlier passes wrote (nine critique passes and
five evaluation passes). Their findings, fixed or open, are carried here; the per-pass files are
removed so the record is what the app is now, not what it was at each step.

## What holds

- **Every read comes from a source the app can reach with what it has.** A profile's friends, lists
  and statistics (both kinds, days read included) come from the Jikan v4 mirror; a friend's and the
  feed's recent activity from MyAnimeList's own lists, with Jikan Edge behind them; the reader's own
  totals from `users/@me`; the account's own manga totals from its own manga list; and the two
  things only MyAnimeList's pages carry — favorites, and the statistics blocks when the mirror
  refuses — through a hidden `WKWebView`, because a plain request is answered with an acceptance page.
- **No read is thrown away silently.** A page that carries none of the blocks a read needs is a
  failure, not an empty answer; a failure publishes the rows already read and keeps the retry; the
  profile cache and the list revisions keep a change made while a read was in flight.
- **A list reads every page and draws once.** A first load paints the shape it will hold
  (`ListSkeleton`, `ProfileSkeleton`), and every empty state names the step out.
- **A friend's list** searches over every name a title can be shown under, opens every status group
  while it searches, waits for the last page before it says there is no match, and draws the friend's
  score as a star and a number with its own label.
- **Every reversal is at hand**: six seconds of Undo for a progress step and a removal, a retry in
  place for a failed read, and the bottom-edge `LedgerFailureBar` for a failed write.
- **Reduce Motion** in every custom animation, 44-point targets, measured contrast in both
  appearances, the system's own controls, and SF Symbols throughout.

## Open

1. **[P2] A friend profile or list whose read fails draws its dashes with no notice.** The
   "unavailable" panels were removed at the owner's request, so a failed load leaves the header at
   "No list totals yet" and the dashes. The reader's own Profile does say "Your public profile could
   not be loaded." with Try again.
2. **[P2] Direct `ContentUnavailableView`s bypass `LedgerEmpty`** in eight places: the catalog, a
   search with no match, a filter with no match, the Feed, the trailer, reviews, the AniList list and
   the AniList section. They do not share its spacing or its actions.
3. **[P3] A removal asks in one place and not the other**: the title page and the editor ask
   "Remove this title from your MyAnimeList list?", while a list row removes at once with six seconds
   of Undo.
4. **[P3] The palette's airing pair is written twice** — the widget extension carries its own
   `AiringInk` with the same shades, because the two targets share no module and a file cannot be
   added to both from here (the project lists its sources).
5. **[P3] The widget's type is fixed**, so at the largest accessibility sizes a card falls back to
   words alone.
6. **[P3] Settings is one 1,240-line scroll** with no index or search.
7. **[P3] A list's failure footer and a title page's friends scan each make a request per friend**;
   the title page scans at most 18 friends.

## Not seen on a device

- Landscape, Split View and Stage Manager.
- Light appearance since the flat panels were added.
- A widget's **+1** tapped on the card, a refused tap's mark, and a large widget family.
- A Lock Screen widget, in any of the three accessory slots.

## Refused by the record

- A second language or a String Catalog; an onboarding, rating prompt or App Store surface; a
  two-way AniList copy; infinite scroll, streaks, re-engagement or any notification the reader did
  not ask for.

## Health

| # | Heuristic | Score | Key issue |
|---|-----------|-------|-----------|
| 1 | Visibility of System Status | 4 | Skeletons, saved-data notes, a written snapshot; a friend's failed load says nothing |
| 2 | Match System / Real World | 4 | "restacks" stays as MyAnimeList's own word; the rest is plain |
| 3 | User Control and Freedom | 4 | A step and a removal both undo; a title-page removal asks |
| 4 | Consistency and Standards | 3 | Two empty-state wrappers and two removal rules |
| 5 | Error Prevention | 3 | A removal asks in one place only; edits disable while saving |
| 6 | Recognition Rather Than Recall | 4 | Remembered filters, recents, snapshots, a visible sort |
| 7 | Flexibility and Efficiency | 4 | Refresh, an editor and a filter sheet from the keyboard |
| 8 | Aesthetic and Minimalist Design | 4 | One heading per screen, one row per idea |
| 9 | Error Recovery | 4 | Every failure keeps the page and says why |
| 10 | Help and Documentation | 4 | Every dead end names the step out |
| | **Total** | **38/40** | **Excellent** |

| # | Dimension | Score | Key finding |
|---|-----------|-------|-------------|
| 1 | Accessibility | 4 | 44 pt targets, measured contrast, labels, Reduce Motion |
| 2 | Performance | 4 | Mirror lists decoded off the main actor and kept a minute; page loads serialised, one at a time; snapshots read at launch |
| 3 | Appearance & Theming | 3 | The palette is complete, and written twice |
| 4 | Platform Conformance | 4 | Native throughout; one private symbol behind the App Group read |
| 5 | Adaptivity | 3 | Width caps and sidebar tabs; landscape and Stage Manager unseen |
| | **Total** | **18/20** | **Good** |

## The order this suggests

1. Item 1, because it is a page whose failure the reader cannot tell from an empty profile.
2. Item 2, which makes one empty state out of eight.
3. Items 3 and 4, which are renames.
4. Items 5 to 7 wait for the annoyance to be real in use.
