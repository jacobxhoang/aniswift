# Aniswift, what to improve next

Method: read of the app source and the widget extension against `PRODUCT.md`, `DESIGN.md` and `ARCHITECTURE.md`.
The three skills' launchers, detectors and search scripts cannot run here (no shell), and `impeccable context` did not
run: the project context was read directly instead. Mode: Operate.

Order is: the defect that breaks a screen, then the two widget states a reader meets most often, then consistency, then
structure, then what only a device can settle.

## 1. A studio page's first load loses the answer it got

**What to change.** Move the facet page's request out of the view and into the store, the way a list and a profile are
held, so a rebuilt view cannot drop a response that already arrived.

**What it rests on.** A studio page in the simulator answers "No titles found" on its first load and fills after Retry,
while the live API answers every studio tried: Toei Animation, David Production, White Fox (314, 57 titles) and Studio
Pierrot resolve from `producers?q=` and return their titles from `anime?producers=`, with the sort and with `sfw`. The
page's own debug line shows the right filter, page and sort, and the row count it was meant to append never appeared, so
the load did not reach the end of its own function. Retry reading the cache is what fills it.

**Principle.** A failure keeps the page, and a page keeps the answer it already has. A request that a view can outlive is
a state problem, not a network problem.

**Owning skill.** `/fortify` for the state inventory; the fix itself is `/impeccable optimize` only where it touches
cost, because the cost here is not the issue.

**Trade.** The store gains a per-facet cache with its own staleness rule, which is the shape the app already has for
lists, profiles and the feed. The alternative, a retry inside the view, is what has failed four times.

## 2. A widget is empty while the app has the data

**What to change.** Write the shared snapshot from the saved lists when the app restores, not only after a list read or a
profile read.

**What it rests on.** `writeWidgetSnapshot()` is reached from two places: `updateList` (`Store.swift:604`, through the
700 ms `scheduleWidgetSnapshot()`) and the profile outcome (`Store.swift:181`). A reader who installs the build, opens the
app and adds a widget before opening a list sees "Open Aniswift to read your list." with a saved list already on the
device. It also makes the empty state ambiguous: it reads the same whether nothing has been written or the app has never
run.

**Principle.** The app explains itself once, where the reader is, and a card should never claim there is no data while the
data exists.

**Owning skill.** `/fortify`, because this is the first-use state of the widget surface.

**Trade.** One file write and one timeline reload at launch. The write is cheap next to the poster fetch a timeline
already does.

## 3. A refused **+1** is answered hours later

**What to change.** Let the card say it. When `IncrementProgressIntent` is refused, the row keeps its old count and gains
a quiet mark, and the card's own note says the tap did not land. The app keeps reporting it at launch as it does now.

**What it rests on.** A widget cannot raise an alert, so the intent writes `WidgetFailedWrite` into the snapshot
(`Persistence.swift:333`) and `reportWidgetFailure()` (`Store.swift:672`) says it at the next launch. Between the tap and
that launch the reader sees a count that did not move, which is indistinguishable from a tap that missed, and the tap is
the action this surface exists for.

**Principle.** Feedback arrives where the action happened. A consequence that is honest but late is a consequence the
reader meets as a silent failure.

**Owning skill.** `/fortify` for the state, `/articulate` for the words on the row.

**Trade.** The row gains a third state, so the widget's drawing grows by one mark at small and one at medium. The
alternative is to remove the button from the card, which costs the surface its reason to exist.

## 4. One action, two names

**What to change.** "Remove from List" and "Remove from My List" become one; "View on MAL" and "View on MyAnimeList"
become one.

**What it rests on.** `TitleScreen.swift:294` ("Remove from List") against `TitleScreen.swift:2356` ("Remove from My
List") in the editor, and `TitleScreen.swift:275` against `TitleScreen.swift:2046` on a review. These are the
inconsistent-pattern and jargon items the evaluation rates highest after the two above.

**Principle.** A reader learns a control once. Two names for one action makes him check whether they are two actions.

**Owning skill.** `/articulate`: this is a content model with two entries for one concept.

**Trade.** None. Note that `DESIGN.md` already states the rule the app is breaking: a row names what it opens or sets,
and the region's own words are kept rather than renamed, so "interest stacks" stays and "My List" does not.

## 5. A list's first read is unbounded and says nothing about itself

**What to change.** The group header says how far the read has got ("Reading 6 of 12 pages") and Cancel stops it. The
list keeps reading every page, as `evaluation-aniswift.md` decided it should.

**What it rests on.** A list reads every page on open, up to fifty requests, and the only sign is the "+" on the group
count. A pull-to-refresh now returns at once, so the run continues behind a settled screen with nothing to say it is
running, and leaving the tab is the only way to stop it.

**Principle.** Visibility of system status, and user control: a long operation the reader started is an operation he can
watch and stop.

**Owning skill.** `/optimize` for the cost, `/fortify` for the cancel state.

**Trade.** The header gains a state and a stop, which is more UI on a row that is currently three elements. The
alternative is a lazy list, which would take away search across every entry.

## 6. A widget card is dead outside its rows

**What to change.** `.widgetURL` on each card, and a route the app answers for it: the card opens the list it draws.

**What it rests on.** Each row is a `Link` into `org.aniswift.ios://title/…`, and `AniswiftApp.openWidgetLink`
(`AniswiftApp.swift:134`) answers it. The card's own margin and its footer answer nothing, which on iOS is where a
reader taps a widget that is not a button.

**Principle.** A tap that lands on the card should do what the card is about.

**Owning skill.** `/journey`, because the route is a small flow, then `/organize` for the URL's shape beside the title
route.

**Trade.** A second URL shape to keep, and a launch that lands on the list rather than on a title, which is the less
specific of the two.

## 7. Settings cannot be searched or scanned

**What to change.** Fewer top-level sections with an index, and sub-screens for the families that already have them.
Search only if the grouping is not enough.

**What it rests on.** `SettingsScreen.swift` is 1212 lines and every section is a `Section` in one scroll, while the app
has search in the catalog screens only (`CatalogScreens.swift:256`, `:1097`, `:1322`, `:1327`, `:1798`).

**Principle.** Recognition rather than recall: a preference the reader set once and wants again should be findable
without scrolling a list he does not remember the order of.

**Owning skill.** `/organize`.

**Trade.** Grouping changes a screen the one reader already knows. With one user and no second account to design for,
this is the cheapest item on the list to refuse, and the honest recommendation is to do it only if the scroll is a real
annoyance in use.

## 8. The statistics card stops at medium

**What to change.** A large family that carries all four totals, and the profile name above them.

**What it rests on.** `AniswiftStatsWidget` declares `.systemSmall` and `.systemMedium` only
(`AniswiftWidgetExtension.swift:868`), while its view already knows four totals and the medium grid draws two rows of two.

**Principle.** A size a reader asks for should exist when the data is already there.

**Owning skill.** `/impeccable layout`.

**Trade.** A third layout to keep in step with the app's Profile panel, which draws the same four figures.

## Structural, and outside what these tools can change

- The palette is written twice: `AiringInk` in the extension repeats two of `Palette`'s measured values, because the
  two targets share no module, and a file added to both is a project-file change. One colour change currently lands in
  two places.
- Widget type does not scale at the accessibility sizes, where every card falls back to words alone. It is the correct
  fallback and it is still a compromise.
- The App Group is read back through `SecTaskCopyValueForEntitlement`, a private symbol with a `dlsym` fallback. It is
  the one place no review would accept, and it exists because iOS publishes no call that lists a signature's groups.
- The live producer request fails on a first load in the simulator for a reason the app has not yet been able to state.

## Only a device settles these

- Landscape, Split View and Stage Manager have not been seen, so adaptivity is asserted by code.
- Light appearance has not been seen on a device since it was added.
- The large Last Updated and Next Episode cards have not been seen since the row layout changed.
- A row that carries both a `Link` and a `+1` button has not been tapped on a device.

## Refused by the record, and not to be revisited

- A second language or a String Catalog: `PRODUCT.md` states the app is English throughout, written for its one reader.
- Onboarding, marketing copy, a rating prompt or an App Store surface: refused with distribution beyond the owner.
- A two-way AniList copy: the mirror is one-way by decision.
- Infinite scroll, streaks, re-engagement or any notification the reader did not ask for: refused by the stance.

## The order this suggests

Do item 1 first, because it is a screen that does not work. Then item 2, which removes the widget's most common empty
state in one write, and item 3, which answers the action that card exists for. Item 4 is a rename and costs nothing.
Items 5 to 8 are improvements with a UI cost, so each waits for the annoyance to be real in use.
