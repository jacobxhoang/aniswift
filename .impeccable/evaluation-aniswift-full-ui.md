# Aniswift, full-app UI review

## Anti-Pattern Verdict

Clean. No confirmshaming, prechecked consent, fabricated urgency, streak mechanics, disguised ads, attention bait or engagement metrics. The one thing close to jargon overload is a diagnostic request line now drawn under an empty catalog page.

## Priority Issues

### Major

**Studio and producer pages offer no way to change the order**

- **What happens:** The sort menu appears only on genre and theme pages (`CatalogScreens.swift:1335-1351`). Studio and producer pages are pinned to `Newest first` (`CatalogScreens.swift:1354-1358`), which sends `order_by=start_date&sort=desc&nulls=first` (`CatalogScreens.swift:1219-1227`, `:1258-1264`). A genre page offers five orders; a studio page offers none.
- **Why it matters:** A reader looking at a studio's catalogue cannot order it by rating, popularity or oldest first, and the pinned order is the one that has repeatedly answered empty on those pages, with no control to change it.
- **Breaks:** User control and freedom; flexibility and efficiency of use.
- **Change:** Give studio and producer pages the same sort menu as genre pages, starting on the provider's own order, and keep the newest-first request only as a deliberate choice.

**AniList list rows open nothing**

- **What happens:** Rows on the AniList mirror are static `HStack`s with a poster, a name and two figures (`SettingsScreen.swift:1182-1204`). Every other list row in the app is a `NavigationLink` to a title. Tapping one does nothing.
- **Why it matters:** A page of familiar titles becomes a dead end: the reader can see what is on the mirror but cannot open any of it.
- **Breaks:** User control and freedom; dead ends.
- **Change:** Make each row a link to the catalog title page. Opening a page does not edit the mirror, so the one-way constraint stays intact.

### Minor

**A diagnostic request is printed in an empty catalog page**

- **What happens:** When a catalog page finds nothing, `PosterResults` puts `lastRequest` under the empty state in `.caption2.monospaced()` (`CatalogScreens.swift:1585-1593`), and a load appends `· N rows` to it (`CatalogScreens.swift:1703`). It reads, for example, `producers · Studio Pierrot · page 1 · Newest first · 0 rows`.
- **Why it matters:** A reader sees build vocabulary where the app's own rule is one plain sentence naming the step out. About already carries the app's diagnostic surface (`AniswiftApp.swift:2227-2237`).
- **Breaks:** Match between system and the real world.
- **Change:** Keep the request out of the empty state; one sentence and Retry belong there, and the request belongs with the other diagnostics.

**Show more and Show all are smaller than a touch target**

- **What happens:** `ShowAllButton` is a footnote-sized borderless button with no minimum height (`CharacterScreen.swift:766-776`). It controls the title summary (`TitleScreen.swift:643-648`), a person's voiced roles (`CharacterScreen.swift:466-470`) and staff credits (`:557-560`).
- **Why it matters:** The control is easy to miss and harder to hit than every other button on those pages.
- **Breaks:** Touch target minimum; consistency and standards.
- **Change:** Give it the 44-point frame and content shape the other controls use.

**Many rows give no sign they were pressed**

- **What happens:** `NavigationLink` rows use `.buttonStyle(.plain)` in the character directory (`CharacterScreen.swift:143`), voice roles and credits (`:519`, `:547`), a friend's friends and recent updates (`AniswiftApp.swift:1530`, `:1590`), a friend's list (`AniswiftApp.swift:1749`) and the reviews list (`TitleScreen.swift:1905`). Posters and portraits elsewhere use `LedgerTileButtonStyle` (`AniswiftApp.swift:795-804`).
- **Why it matters:** The same app answers a touch with a dim on one page and silence on another, so a press is never a reliable signal.
- **Breaks:** Consistency and standards; touch feedback.
- **Change:** Apply one row button style to every tappable row.

**The friends shelf is drawn two different ways**

- **What happens:** The Profile page uses scaled 72-point avatars, two-line handles, `LedgerShelf` snapping and a dimming press (`AniswiftApp.swift:1318-1358`). A friend's page uses fixed 64-point avatars, one-line names, a plain `ScrollView` and a press with no feedback (`AniswiftApp.swift:1505-1543`).
- **Why it matters:** The same kind of thing, a person one can open, looks and behaves differently depending on whose page it is on.
- **Breaks:** Consistency and standards.
- **Change:** One shelf component for both, with the same avatar, caption and press.

**Scores wear a second colour**

- **What happens:** A friend's activity score is a yellow filled star (`TitleScreen.swift:2090-2094`) and a friend's list spells it `★ 10` as text (`AniswiftApp.swift:1767`), while the reader's own scores are monospaced secondary figures with no star (`CatalogScreens.swift:587-596`, `TitleScreen.swift:588-589`).
- **Why it matters:** The design record fixes one accent at a time and no view state with a colour of its own; a system yellow breaks both.
- **Breaks:** Consistency and standards; aesthetic and minimalist design.
- **Change:** Use one score treatment in every place a score appears, taking the tint or the secondary label rather than a free colour.

**Save failures land on three different surfaces**

- **What happens:** A failed quick edit raises an alert (`TitleScreen.swift:2515-2522`), the full editor puts `Text(error)` into the form (`:2354`), and the rest of the app reports failures in the bottom-edge `LedgerFailureBar` (`AniswiftApp.swift:104-109`, `:686-710`).
- **Why it matters:** A reader learns no reliable place to look after a write fails; one of the three stops the screen.
- **Breaks:** Consistency and standards; error recovery.
- **Change:** Choose one failure surface for writes and route every editor through it.

**Removal asks for confirmation in one place and not another**

- **What happens:** A swipe removes an entry at once and offers six seconds of Undo (`CatalogScreens.swift:619-627`, `:663-702`). The title page's menu and the full editor first ask "Remove this title from your MyAnimeList list?" (`TitleScreen.swift:337`, `:2271`).
- **Why it matters:** The same reversible action is guarded differently, so the app's own rule, that a removal is never a question, is not the rule the reader meets.
- **Breaks:** Consistency and standards.
- **Change:** Pick one rule and apply it to both paths; Undo already carries the reversal.

**A person's biography keeps its source credit in the prose**

- **What happens:** A character page splits the trailing `(Source: …)` or `[Written by MAL Rewrite]` into a footnote (`CharacterScreen.swift:237-255`, `:311-326`). A voice actor or mangaka page passes the whole `about` to `BiographyText` (`CharacterScreen.swift:449-456`).
- **Why it matters:** The same text is a caption on one person's page and body copy on another's.
- **Breaks:** Consistency and standards.
- **Change:** Run both summaries through the same credit split.

**First loads switch between skeletons and bare spinners**

- **What happens:** Lists, Discover, the Feed and the title page have shaped skeletons (`CatalogScreens.swift:2046-2138`, `TitleScreen.swift:1439-1476`). The AniList mirror, a friend's profile and several title sections show only `ProgressView` (`SettingsScreen.swift:1120-1122`, `AniswiftApp.swift:1455-1457`, `TitleScreen.swift:154-156`).
- **Why it matters:** A screen either holds its shape while it loads or assembles itself around a spinner; the two read as different products.
- **Breaks:** Visibility of system status; consistency and standards.
- **Change:** Give first loads a skeleton, and reserve spinners for a page that already has its rows.

**No screen uses a large title**

- **What happens:** All five top-level tabs and nearly every pushed page set `.navigationBarTitleDisplayMode(.inline)` (`CatalogScreens.swift:353-354`, `:1080-1081`, `:1970-1971`, `AniswiftApp.swift:1253-1254`).
- **Why it matters:** A top-level screen gives up the position and wayfinding a large title provides on iOS; every page reads as a detail page.
- **Breaks:** Consistency and standards; platform conformance.
- **Change:** Use large titles for the five tabs, collapsing on scroll, and keep inline titles for pushed pages.

### Cosmetic

**Empty states bypass the shared wrapper**

- **What happens:** Direct `ContentUnavailableView`s appear in reviews, the trailer, the catalog and the AniList mirror (`TitleScreen.swift:1915`, `:1368`, `CatalogScreens.swift:1149`, `:1796`, `SettingsScreen.swift:954`), while `DESIGN.md:87` names `LedgerEmpty` as the one holder.
- **Why it matters:** The same condition gets different spacing and a different set of actions.
- **Breaks:** Consistency and standards.
- **Change:** Route them through `LedgerEmpty`.

**Chevrons use tertiary label colour**

- **What happens:** Review-list and friend-activity chevrons use `.foregroundStyle(.tertiary)` (`TitleScreen.swift:1899`, `:2103`), where the rest of the app uses `.secondary`.
- **Why it matters:** In light appearance they nearly disappear against the canvas.
- **Breaks:** Recognizability of an affordance.
- **Change:** Use `.secondary` for the same glyph everywhere.

## Positive Findings

- One failure family covers saved-data notes, section failures and the app's own bottom-edge notice, each with a retry in place (`AniswiftApp.swift:595-710`).
- Empty states name the step out, whether that is the catalog, a cleared filter or MyAnimeList.
- A swipe step and a swipe removal both keep six seconds of Undo, and the notice is announced to VoiceOver (`AniswiftApp.swift:113-116`, `CatalogScreens.swift:686-702`).
- Poster zoom has a named VoiceOver action where a double tap cannot reach (`TitleScreen.swift:1283-1289`), and biography spoilers are separate reveal controls (`CharacterScreen.swift:821-847`).
- Reduce Motion is honoured in every custom animation, including skeletons, group headers and press states.
- Keyboard accelerators cover the five tabs, refresh, the title editor and the list filter sheet.
- Artwork scales with Dynamic Type up to a cap, so shelves and rows keep their shape at accessibility sizes.
