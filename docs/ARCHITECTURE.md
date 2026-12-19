# Aniswift — Project and API Analysis

Static analysis of the repository at commit `45c6128` (2026-11-25), plus read-only probes of the three live
APIs. Documentation was revised on 2026-11-25 for the settings layer, the preferred-title-language behaviour and
the current CI workflow, and again for the injected API client, the persisted-snapshot writer, the privacy
manifest and tag-driven releases. Nothing was compiled or run: there is no macOS/Xcode in this environment, so
build behaviour is unverified.

## 1. At a glance

Aniswift is a native SwiftUI anime and manga tracker for iPhone and iPad (iOS 17+ deployment target, built with
Xcode 26). It signs in to MyAnimeList with OAuth, keeps the user's anime/manga lists in sync, browses a catalog,
and follows friends' public activity. A settings layer controls the accent color, display language, link
handling, launch tab, tab-bar behavior, cache clearing, search-history clearing and which groups appear on a title
page. There is no
backend and no database: the app talks directly to three third-party HTTP APIs and keeps state on the device.
`AniswiftTests` holds Swift Testing suites for the shared decoder, title parsing, the activity-date heuristics,
stack-link parsing, the store's list sync and the OAuth callback; there are no UI or network tests.

The repository used to contain a web app and a Cloudflare Worker (`web/*`, `worker.js`, `package.json`, Render
configs). Those were deleted in `5fe096a "Retire the web app and remove review thumbs-up"` and
`13b061f "Remove retired Render deployment files"`. Today the repository is iOS-only.

## 2. Repository and build configuration

| Item | Value |
| --- | --- |
| Xcode project | `ios/Aniswift.xcodeproj` (`objectVersion = 56`), shared scheme **Aniswift** |
| Bundle identifier | `org.aniswift.ios` |
| Deployment target | iOS 17.0 (device family 1,2: iPhone and iPad) |
| Swift | 5.0; Liquid Glass and tab-bar-minimize paths guarded by `#available(iOS 26.0, *)` |
| Version | `MARKETING_VERSION = 1.0`, `CURRENT_PROJECT_VERSION = 1` |
| Dependencies | **Kingfisher 8.12.0** (images) and **YouTubePlayerKit 2.0.5** (YouTube trailers and embedded videos), both pinned `exactVersion`, via Swift Package Manager |
| Tests | `AniswiftTests` unit-test bundle, Swift Testing, hosted by the app target; six suites, no UI tests |
| Privacy | `ios/Aniswift/PrivacyInfo.xcprivacy`: no tracking, no developer-collected data, UserDefaults and file timestamps |
| Formatting | `swift-format` from the Xcode 26 toolchain against the repository's `.swift-format` (120 columns, 4 spaces, existing line breaks respected); CI lints only files a change touches |
| URL scheme | `org.aniswift.ios` (OAuth callback `org.aniswift.ios://oauth`) |
| Info.plist | `AniswiftMALClientID` (the repo ships an iOS Client ID; CI overwrites it from a secret when one is set), `AniswiftAniListClientID`, `UIBackgroundModes` `audio` (Picture in Picture), portrait + landscape orientations |
| Assets | App icon |
| Preferences | `UserDefaults.standard`, all keys prefixed `aniswift.settings.`; app-wide, not per account |
| CI jobs | `format`, `test`, `ipa`, `release` in `.github/workflows/ios.yml`; one build per push, releases on `ios-v*` tags |

## 3. File map

| Path | Lines | Contents |
| --- | ---: | --- |
| `README.md` | 109 | Product overview: banner and badges, features, download channels, setup, data sources, project structure, development notes, documentation links and credits |
| `docs/PRODUCT.md` | 95 | Product record: platform, users, purpose, positioning, operating context, capabilities and constraints, brand commitments, evidence and principles |
| `docs/DESIGN.md` | 175 | The interface's own reference: the world, colour and layout tokens with measured contrast, components, interaction, accessibility, copy rules and open items |
| `docs/context-aniswift.md` | 38 | The design operating brief: users, product and constraints by reference, the ethical stance including the patterns this product refuses, what success means, and the open questions |
| `docs/evaluation-aniswift.md` | 48 | The short UX record: what holds, what fails, what is missing, and the patterns considered and refused |
| `.impeccable/evaluation-aniswift-current.md` | 95 | The current review: what holds, the open items ranked by severity, what is unseen on a device, the health scores and the order the open items suggest; it carries every earlier pass and replaces the fourteen per-pass reports |
| `docs/assets/banner.svg` | 28 | The README's banner: the wordmark and tagline beside a ledger poster rail, in the app's black and white |
| `docs/decisions.md` | 114 | The decision log: each decision with who decided it, why, what was rejected and what it rests on |
| `ios/README.md` | 455 | Simulator/device setup, feature walkthrough, settings reference, data sources, MAL OAuth registration, CI secrets, nightly and tagged releases, development tools, manual verification checklist |
| `docs/ARCHITECTURE.md` | 651 | This analysis: structure, APIs, state, caching, settings, CI and risks |
| `ios/Aniswift/API.swift` | 2913 | `APIError`, `Page` (with the provider's total), `MALCallback` redirect validation, Keychain-backed `MALSession`, redirect-blocking `MALTransport`, `SessionKeychain`, the `APIClient` protocol the store runs on (including the client ID it reads from the bundle), the `API` client (OAuth, lists, catalog cache with saved title pages, batched English titles with the remembered `TitleNameCache`, title lookup gate, private request queue, `catalogQuery` for the adult-content filter), the Jikan v4 mirror (friends, statistics and lists, kept a minute), `PageBrowser` (a hidden web view that loads the pages MyAnimeList serves to a browser), the AniList client (implicit-grant sign-in, the client ID the build ships, `AniListCallback`, `AniListSession`, `AniListEntry` and its Keychain), title-page section requests, catalog decoding helpers, `ASWebAuthenticationSession` wrappers, `AiringSchedule` and `AiringScheduleCache` (which writes its answers to `AiringScheduleSnapshot`), `myStatistics()` and `myMangaStats()` (the account's own totals), `newsPage(_:refresh:)` and `NewsPage` (MyAnimeList's news page, parsed into `NewsItem`s with their tags, pictures, times, authors and comments), `newsBody(_:)` (an article's page split into `NewsBlock`s: its paragraphs, its pictures and the video it embeds), and `forumTopics()` (the chapter and episode discussions, read from the Manga Series and Anime Series forum pages — the pages the site serves a browser or its acceptance page — so the new topics arrive without the account's token, and, when neither page is served, the API's own list asked for by the term "Discussion", outside the list queue and without renewing the session) |
| `ios/Aniswift/Models.swift` | 1368 | `Kind` (its statuses and its media formats, which the two kinds do not share), `statusLabel`, tolerant `Fields` decoder, `CatalogFreshness`, `TitleLanguage`, `publicURL`, `AiringSlot` (the weekly slot an airing anime takes) and `AiringProgress` (which episode comes next and how many aired — from the schedule AniList publishes, or from the slot, the premiere and the announced length when there is none), `Title` (with `displayName(for:)`), list models (where `ListEntry` carries MyAnimeList's rewatch flag and `ListChange` can start or end one), custom-list models, `Account`, `Friend`, `FriendUpdate`, `TitleReview` (reading both providers' key shapes), interest stacks, `StackLink` (stack URLs inside a description), `NewsItem`, `NewsBlock` (an article's paragraphs, pictures and video), `NewsMarkup` (a paragraph's markup read into links and emphasis without the system's HTML importer), `MALLink` (a MyAnimeList address read as the page the app draws: a title, a character, a person or a profile, with the slug name a link carries), `NewsVideo` (a YouTube embed read as its video id and watch page), `NewsTime` (a news page's time line — "7 hours ago", "Yesterday, 9:46 PM" — read back into the moment it names, and written again for a topic), `NewsTopic` (a chapter or an episode discussion: the work its title opens with, the kind that makes it, the day it was posted, who posted it and how many replies it has, and the topic rows a forum page lists, cut at each `topicRow`, read for their ids, titles, authors, days and replies), `NewsArticle` and `NewsArticleRoute`, `Company` (a studio, producer or licensor: its logo, names, favorites, established date, its history, how many anime credit it and its links), `CompanyLink`, `Magazine` (a manga magazine and how many manga it holds), and the routes `CompanyRoute`, `MagazineRoute`, `MagazinesRoute` and `CompaniesRoute`, navigation route types |
| `ios/Aniswift/Store.swift` | 1508 | `@MainActor` `@Observable`: account lifecycle, list sync with revision guards and reported failures (plus an `entries` index, so a poster tile reads its saved row in one step), `listIsSyncing(_:)` (a first load, a refresh or a page read, which is what a list's skeleton follows), the account's own statistics read from MyAnimeList instead of the public provider's week-old copy (`loadProfileStats`), every page of a list read after the first in one run that publishes once (`loadWholeList`, up to 50 pages, ending on the first page that adds nothing or fails, so a long list is not re-encoded and redrawn per page), a refresh that waits for a page read already in flight instead of returning without one, custom-list organisation, friend feed batching (the first page gathers one group of twelve friends' recent updates and draws without filling from their lists; each page asked for by the scroll can read up to four groups and then older list pages until it holds twelve rows, with history cursors keeping the next page alive on a small friend list), a friend's public list read in batches of pages (`FriendListBatch`), `resolveNames(in:)` (the English titles of one page, batched per kind) and `named(_:)`, `openFeed()` (a saved page older than a minute is refreshed on open, the same window public user data is kept for, and a pull always asks the network for the friend list and each friend's activity), `PublicDataStatus` and public-refresh backoff, profile cache (statistics, favorites, favorite characters and people), activity-date heuristics (reusing one formatter per format), `plainMessage` (one plain sentence for every failure), `friends(of:)` (a friend's own friends, from their public profile), `writeWidgetSnapshot()` (the three most recently updated rows of each kind, named in the chosen title language, plus the account's totals, rewritten into the App Group container after a list write, after a profile read and at launch), `catalogAnswer(_:)` and `remember(_:key:)` (the last answer each catalog page gave, kept outside the view that asked for it, so a screen rebuilt mid-request keeps its rows), and the news tab: `loadNews(reset:refresh:)` pages and appends MyAnimeList's news with its own failure message, `loadNewsBody(_:)` reads one article's blocks once and keeps them per article, `loadNewsTopics()` reads the chapter and episode discussions while the reader is signed in, keeps the ones posted in the last week, and drops them on sign-out; `newsTopicIsMine(_:)` answers whether a discussion's work is on the reader's own list, which is the test the feed draws the discussions by; and `newsTopicTitle(_:)` and `loadNewsTopicTitle(_:)` resolve the work a discussion is about from the reader's list or the catalog, once per subject |

| `ios/Aniswift/Persistence.swift` | 504 | `SnapshotWriter` (one serial queue for every snapshot file), `PublicDataStatus`, `SavedList`, `ListCache`, `FriendHistoryCursor` and `advancedHistoryCursors`, `FriendFeedCache`, `TitleNameCache` (the English titles resolved so far), profile statistics and favorites models (with the favorite characters and people), `ProfileCache` and `AiringScheduleSnapshot`, and the widget's share of them: `WidgetRow`, `WidgetStats` (the four totals the statistics widget draws, a figure left out where the provider has none), `WidgetSnapshot` (the three most recently updated rows of each kind and those totals, written to the App Group container) and `WidgetCredentials` (the token a widget button needs) |
| `ios/Aniswift/AniswiftApp.swift` | 3141 | App entry, five-tab root (the iOS 18 `Tab` API with an iOS 17 `tabItem` fallback, the iOS 26 minimize behaviour behind `LedgerTabBarMinimization`), launch-tab selection, accent tint and the chosen appearance, the welcome tour (`WelcomeTour`, in a navigation stack of its own with the step as its title and a Skip toolbar button: five pages — Welcome, Anime and Manga, Discover, the Feed and the Profile — one glyph in a glass circle, the page's name and one sentence that says what the menu holds, centred on the page and scrolling when the reader's type needs the room — the glyph gives room back to the words at the accessibility sizes, at 72 points with the page tightened — a material bottom bar over the page holding the dots, the round glass Back and the prominent glass Next that turns into Get Started, with a hairline along its top edge, the two merged in a `GlassEffectContainer` on iOS 26 and the ledger's own controls before it, one snappy slide for a turn and nothing moving under Reduce Motion, opened on the first launch by the tour seen flag and played again from About), and open-URL handling (a social link opens its app first; a MyAnimeList page the app does not draw itself — a forum topic, a stack, a review — opens in the app's web page sheet `WebPageScreen` whatever the in-app links toggle says; any other web link follows the toggle through `InAppBrowser`'s Safari sheet; and `openWidgetLink`: a widget's row opens its title, and the card's own margin opens the list or the profile it draws), the lock (`updateLock` and `LockScreen`, with a cover while the app is inactive), navigation destinations (every tab stack's and a news link's sheet's through `ledgerDestinations(store:)`, a news row's article, a studio chip's company page and a serialization chip's magazine page among them), palette/layout constants (the tokens, with every container's fill the system's `secondarySystemBackground`, so the edge tokens clear the 3:1 floor on either canvas, the two airing states of a list row and a tile press style), shared components (`LedgerShelf`, `LedgerViewAll`, `Art`, `PreferredTitle` (which reads the remembered name before it asks for one), `CoverTile` (one VoiceOver row, score named, pressed through `LedgerTileButtonStyle`), `Rail` (a poster width that follows Dynamic Type), `TitleRow`, `SignInButton`, `LedgerEmpty` (the one empty state, the system's own view), `SavedDataNote` and `LedgerProblem` (the one notice panel and every retry, behind `ledgerNoticePanel`), `LedgerFailureBar` (the app's own failure at the bottom edge, dismissed in place instead of by a dialog), `SkeletonLoadRow` (one row's blocks while a next page loads), `TitleRowSkeleton` (a `TitleRow`'s 40-point thumbnail and name, status and score lines, used by a friend's list) and `FriendsRailSkeleton` (the heading and round portraits a friends rail holds while its list is read), `SocialLinks` (a Twitter, Instagram or Facebook link opened in its app, or its page when the app is missing), one round `ledgerGlassCircle` control for a button that floats over a picture, one accent-tinted primary capsule for `ledgerProminentButton`), the surface modifiers (`ledgerPanel` — the system's own card fill, with continuous corners and no outline — and its `ledgerFlatPanel` and `ledgerHeroPanel` names, `ledgerNoticePanel`, `ledgerSwitch` for a switch that keeps the platform's green whatever the accent is), `ProfileSkeleton` (the identity card and statistics panel held as quiet blocks while a profile's first totals load), `AccountScreen` (whose friends, days and favorite shelves follow the Profile toggles, and whose friends read as round portraits with the handle under them), `FriendProfileScreen` (whose own friends open their profiles, each a round portrait under the statistics), `FriendMediaListScreen` (which reads the list to its end and counts the rows it holds), `AboutScreen` (which reads back the app's identifier, the installed extension's, the App Groups the signature carries, the one that opened and whether a snapshot was written) |
| `ios/Aniswift/SettingsScreen.swift` | 1331 | `AccentChoice` (a light and a dark value per choice, with the swatch's own shade), `AppearanceChoice` (System, Light or Dark), `SettingKey` (including `shows(_:)` for a section's hide switch), `DetailSection` (and its `all` list, the sections switch included), `DetailPreferences` (the Details Page toggles for one kind, read once), `ProfileSection` and `ProfilePreferences` (the Profile page toggles, read once), `SectionsSettingsScreen` (the Hide Sections screen: a switch per Discover shelf, per Feed list and for the next-episode line under a list row) and `SectionsPreferences` (the hidden sections, read once), `SettingsScreen` (including the AniList section, then About, then sign out, every row drawn by `SettingsRow` as its title alone), `BehaviorSettingsScreen` (the title language, in-app links, the adult-content switch and the launch screen), `LaunchSection` (a list group's switch, one per group and shared by both kinds, with `collapsed(for:)`), `LaunchSectionsScreen` and `LaunchToggle`, `LockSettingsScreen` (the lock switch and its timer rows), `DetailsSettingsScreen` (with the switch for everything below a summary), `ProfileSettingsScreen` (the appearance switches), `HeaderSettingsScreen`, `InfoSettingsScreen`, `AniListListsScreen` (the read-only lists), `PreferenceToggle`, `CacheRow`, `SearchHistoryRow` (which drops the searches the search fields keep and nothing else), `AniListSignInScreen` and `AniListWebView` (AniList's page in a web view, which reads the token from the redirect, the page's address or its printed text), settings rows/icons, `InAppBrowser` |
| `ios/Aniswift/CatalogScreens.swift` | 3662 | List status header, `ListSort` / `ListDetailFilter` / `ListFilter` (the order and the chips, remembered per kind, with the format chips taken from the kind itself), `ListFilterSheet` (the sort, its direction, status, format, entry-detail and year chips), `FilterChip` (a chosen chip says so with a checkmark), `ListsScreen` (with an inline retry when a kind's sync failed, a signed-out panel that names the way in beside the catalog, a page-level empty state that offers the catalog and one that clears the filters), Discover shelves with a media switch under the search bar + `PosterShelf` (a poster width that follows Dynamic Type, one spoken tile) /`DiscoverScreen` (a page-level empty state when no shelf loaded), `CatalogFacet` / `CatalogFacetScreen` (a genre or a theme, and the titles it holds sorted; a studio or producer chip opens the company's page instead), `CompanyScreen` (a studio, producer or licensor: its logo, its names, its favorites, the date it was established, its history, its links and its anime a page at a time), `MagazineScreen` (a magazine's name, how many manga it publishes and the manga themselves, a page at a time), `MagazinesScreen` / `CompaniesScreen` (the catalogues, searched and paged, `magazinePage` / `companyPage` reading each answer), `PosterResults` (a search that finds nothing links to MyAnimeList's own, and a page the store already answered is drawn before the request goes out), `CatalogBrowser` (mode, season and year in one toolbar menu, an empty result offering the search cleared or the top rated shelf, and the companies and magazines catalogues from a second menu), `FriendsScreen`, `NextPageIndicator` (which retires itself when a page does not advance), `FeedLoadMore` (the Feed's bottom sentinel, which asks for the next page only when its row is scrolled into view), `SearchResultCard` (a poster with its text capped at the poster's height, so a long summary cuts off), a list that groups in one pass and resolves each row's sort name once rather than inside its comparator (five filters and tens of thousands of name lookups per redraw were what a pull to refresh stalled on), list/Discover/feed, poster-row, text-row, cover-grid and detail skeleton loaders (`PosterRowsSkeleton`, `TextRowsSkeleton`, `CoverGridSkeleton`, `DetailSkeleton`), and the Feed's news article: `NewsSkeleton` (the first page's placeholders), `NewsLoadMore` (the sentinel that asks for the next page), and `NewsArticleScreen` (the title, time, author, comments and tags above the body the page carries: paragraphs with their links and italics read through `NewsMarkup`, each link drawn in the chosen accent and underlined so it is seen for one, pictures at their own proportions — the whole picture at the article's width through `NewsPicture` — that open `PosterScreen` full screen, and an embedded video as the same 16:9 `YouTubeTrailerCard` a title page's trailer draws, which plays in the card and enters the native full-screen player on a tap; a MyAnimeList link in the text opens the app's own page in a sheet — `NewsLinkScreen`, a title read from the catalog or a character, person or profile by id, inside the tabs' destinations — and `ArticleCover` holds the picture the reader opened, with the article's page a safari button in the bar that opens the app's web page sheet for the comments; signed in, the list also carries the discussions of the reader's own anime and manga — `topicRow`, with the work's poster and score looked up once, "New topic: …" under its name, the topic opened in the app's web view and `NewsFeedEntry` mixing both by time, and `FriendsScreen` asks for the topics only when the News section is shown, never while the friends feed loads); and `WebPageScreen` (a MyAnimeList page the app does not draw itself — a forum topic, a stack, a review — in a web view sheet: its title in the bar, a Close button, a safari button for the browser, a loading bar, the back swipe and a new-window link loaded in the same view, presented by `WebPage.present` over whatever the reader is looking at — the topmost view's sheet, so a link inside a sheet opens over that sheet) |
| `ios/Aniswift/TitleScreen.swift` | 2879 | Title detail fan-out and layout, a trailer — or a video a news article embeds — played in the app (`TrailerScreen`: YouTubePlayerKit's `YouTubePlayerView` over the iFrame API, built against the app's bundle id as its origin the way Hako loads its trailers, filling the screen and asking for web full screen the moment playback starts — so the tap on play lands on the full-screen player, and leaving full screen closes the screen — with Picture in Picture, its idle overlay a spinner, its error overlay a reload control and "Could not load the video." for every error but an owner-forbidden embed and the glass X); a title page's trailer is also shown inline as a 16:9 card (`YouTubeTrailerCard`) that plays the video inside the card itself and lets its full-screen button open the native player, the way Hako draws a trailer — the card keeps its place on the page and the video returns to it when full screen ends; a news article's embedded video opens the same full-screen player as a title's trailer, a MyAnimeList link in the text opens the app's own page in a sheet — `NewsLinkScreen`, a title read from the catalog or a character, person or profile by id, inside the tabs' destinations — and `ArticleCover` holds the picture or the video the reader opened, with the article's page a safari button in the bar that opens the app's web page sheet for the comments; signed in, the list also carries the discussions of the reader's own anime and manga — `topicRow`, with the work's poster and score looked up once, "New topic: …" under its name, the topic opened in the app's web view and `NewsFeedEntry` mixing both by time, and `FriendsScreen` asks for the topics only when the News section is shown, never while the friends feed loads), the next-episode countdown an airing anime draws under its header, a header poster that follows Dynamic Type with the name under it, `DetailPreferences` (the Details Page toggles, read once per kind), `TitleFacts` (the payload's studios, authors, genres, themes and serializations, decoded once), genre, theme, studio and producer chips (a studio or producer chip opens the company's page), serialization chips (each opens the magazine's page), collapsible summary, details-page preference gating (one switch hides every section under the summary, and each hidden section is never requested), a failed section that says so and retries in place (reviews, characters, recommendations, stacks), full-screen poster (`PosterScreen`, also a news article's picture: double tap or pinch to zoom, a white 44-point glass X where a back button would sit, and a retry when it cannot load), stack shelf and stack detail (with `StackSummary`, which makes the stack links in a description tappable), list controls, friends' activity (bounded friend scan), reviews shelf and reader, `FlowLayout`, `ListEditor` (full and quick modes) |
| `ios/Aniswift/CharacterScreen.swift` | 1085 | `CharacterReference`, `PersonReference` (with the name as the provider writes it, for a manga header; both are also built from an id and the slug name a news link carries), `CastMember` (prefers Japanese voice actor, keeps their person id), `CastCard`, `CharactersScreen` (grid/list toggle), `CharacterScreen`, `BiographyText` (a biography split where MyAnimeList marks a spoiler, two adjacent markers merged into one hidden region, revealed by tap, and for a person page also folded behind a Show more / Show less control), `CharacterBiography`, `BiographyLinks` (a URL, or a handle on a line that names Twitter, X, Instagram or Facebook, turned into a tappable link), `PersonScreen` (voiced roles and anime/manga staff credits named from one batched `titleNames` request per kind, which also names a sparse node and a row the provider flattened into ids, opened by a voice actor or a mangaka), `PersonRole`, `PersonCredit`, `CharacterVoice`, `PortraitCard`, `displayPersonName` |
| `ios/AniswiftWidgetExtension/AniswiftWidgetExtension.swift` | 1270 | The Home Screen and Lock Screen extension: `WidgetRow` and `WidgetSnapshot` (its own copy of the shared file's shape), `WidgetCredentials`, `AniswiftWidgetProvider` (one per kind, which fetches the three posters and asks AniList for the next episode of each anime row while it builds the timeline), `WidgetAiring` (the countdown sentence a row draws) and `ScheduleAnswer` (AniList's GraphQL answer, read for `nextAiringEpisode`), `AniswiftWidgetView` (the newest row medium and the three the snapshot keeps large, under no heading of its own; on the Lock Screen its inline, rectangular and circular accessory layouts draw the name beside its progress, vibrant with no card colour and no button), `AniswiftWidgetRowView` (its poster, bar and **+1**, and "Not added. Open Aniswift." when the last tap was refused), **Next Episode**: `AniswiftAiringView` (one card small, that card beside a picture medium, three rows large; on the Lock Screen its accessory layouts draw the name and the countdown, and a ring of the days until the episode with the count in the middle for the circular slot) and `AniswiftAiringRowView` (every size carrying the green countdown and how many episodes are behind, the small one as words alone and the larger ones with the picture, the bar and the **+1**), `WidgetProgressBar` and `AddOneButton` shared by both, the poster's glyph fallback, `AniswiftAnimeWidget`, `AniswiftMangaWidget` and `AniswiftAiringWidget` (each also offered as an inline, rectangular and circular Lock Screen accessory), `IncrementProgressIntent` with `WidgetList.addOne` (one episode or chapter straight to MyAnimeList), and **Profile Statistics**: `WidgetStats`, `AniswiftStatsEntry`, `AniswiftStatsProvider` (the saved snapshot, no request), `AniswiftStatistic`, `AniswiftStatsView` (two totals small, each with its glyph and a rule between them; four in a 2×2 grid medium; the same four at a larger size large; "Open Aniswift to read your statistics." until one is written; on the Lock Screen its inline and rectangular accessory layouts draw the two counts, each figure with its unit under it), `AniswiftStatsWidget` (with no circular slot), `WidgetRoute` (the address a card opens when the tap lands outside its rows: the list a list card draws, the profile for the statistics card) |
| `ios/AniswiftTests/DecodingTests.swift` | 47 | `Fields` decoder and fallback-key tests |
| `ios/AniswiftTests/TitleTests.swift` | 102 | Title parsing, naming and sparse-title tests |
| `ios/AniswiftTests/ActivityDateTests.swift` | 47 | Activity-date parsing heuristics |
| `ios/AniswiftTests/StoreTests.swift` | 856 | A stub `APIClient` plus list-sync, optimistic-edit, failure-reporting, feed-cursor, friend-list batch, English-title batching, whole-list reading, news-paging, news-markup, news-link, news-topic, company and magazine tests |
| `ios/AniswiftUITests/ListNavigationTests.swift` | 69 | A UI test that opens a list tab and walks into a title, so navigation is exercised on a running app rather than in the store alone; it tells the welcome tour it was already seen, so a fresh simulator walks the list and not the tour |
| `ios/AniswiftTests/CallbackTests.swift` | 52 | `MALCallback` redirect validation: scheme, host, path, fragment, state and code |
| `ios/AniswiftTests/StackLinkTests.swift` | 59 | `StackLink` stack-URL parsing and description segmentation |
| `ios/Aniswift/Info.plist` | 58 | Bundle keys, MAL client-ID placeholder, AniList client ID, `NSFaceIDUsageDescription`, URL type, orientations |
| `ios/Aniswift/PrivacyInfo.xcprivacy` | 31 | Privacy manifest: no tracking, no collected data types, UserDefaults and file-timestamp reasons |
| `ios/build-signed.sh` | 83 | Ad Hoc IPA export: temporary keychain, profile validation, manual signing, `release-testing` export |
| `.github/workflows/ios.yml` | 375 | Format check (skipping the unformatted files, reported as warnings), unit tests, optional client-ID injection, build-number stamping, unsigned/signed IPA build, tagged release, rolling nightly prerelease |
| `.gitignore` | 3 | `.env`, `.env.*`, `artifacts/` |

## 4. Architecture

```
AniswiftApp (@main)
 └ TabView: Anime | Manga | Discover | Feed | Profile
    each tab = NavigationStack + navigationDestination for
    Title, Friend, CharacterReference, PersonReference, CatalogFacet and
    route types (stacks, stack lists, collection grids, characters, reviews,
    friend lists, catalog browser/results, custom lists)
    Pushes that reach titles, friends, characters or facets use value routes;
    mixing destination closures with value links makes the next screen appear
    beneath the pushed one.
 └ .environment(Store)
 └ @AppStorage accent / lastTab / tabBarBehavior

Views (ListsScreen, DiscoverScreen, FriendsScreen, AccountScreen,
       TitleScreen, CharacterScreen, SettingsScreen, ListEditor, …)
   │  read Store state, call Store methods, use API for catalog reads
   │  read preferences with @AppStorage so open screens update live
   ▼
Store (@MainActor, @Observable)
   │  account, lists, organisation, friends/activity, profile cache, messages
   ▼
API (@MainActor)
   ├── MyAnimeList v2  (authenticated: identity, lists, writes)
   ├── Tenrai         (catalog of record, stacks, reviews, Jikan-v4-shaped)
   └── Jikan Edge     (public user data, catalog fallback)
```

State ownership:

- **Keychain** — the MyAnimeList session (client ID, access token, refresh token, expiry).
- **Caches directory** — list snapshot, friends-feed snapshot, public profile cache and saved title pages. All
  written with `.completeFileProtectionUntilFirstUserAuthentication`, off the main actor through `SnapshotWriter`.
  A build the Keychain refuses — a simulator build without the Keychain entitlement answers `errSecMissingEntitlement`
  to every `SecItemAdd` — keeps the MyAnimeList and AniList sessions there instead (`Aniswift-session-v1.json`,
  `Aniswift-anilist-session-v1.json`) at the same protection; the Keychain stays the copy whenever it accepts the
  item, and signing out removes both.
- **UserDefaults** — settings (`aniswift.settings.*`), per-account custom lists and hidden titles, legacy saved
  favorites.
- **Kingfisher** — poster/avatar memory (1 hour) and disk (30 days, 500 MB) caches; images are downsampled to the
  size they are drawn at.
- **In-memory** — 5-minute catalog cache (1 minute for `users/*`), in-flight request de-duplication, the last page a catalog request gave, title-lookup
  coalescing, view-local state. Settings → Clear Cache drops this catalog cache along with the image and URL
  caches.
- **Observation** — `Store`, `AniListClient` and `AiringScheduleCache` are `@Observable` (iOS 17 and later). A root
  `.environment(_:)` injects, `@Environment(Type.self)` reads, and a body redraws only for the properties it reads,
  so a list opens without every row reacting to an unrelated account change. A shared instance is held in a plain
  `let`; `ObservableObject` and its wrappers are used nowhere.
- **App Group** (`AppGroup`, which reads the groups its own signature carries and takes the first that opens) — both
  bundles resolve it the same way, since a group is fixed at signing rather than chosen by the app. What the Home
  Screen widgets draw: the three most recently updated rows of each kind, the anime being watched, and the account's
  four totals, a figure left out where the provider has none
  (`Aniswift-widget-v1.json`), and the access token a widget's **+1** needs
  (`Aniswift-widget-token.json`). The token is the one copy outside the Keychain, because an extension cannot read
  the app's Keychain item without a keychain access group whose name is only resolved at signing; the file is
  protected until the device is first unlocked and is removed when the account signs out.

## 5. External APIs

| Provider | Base URL | Role |
| --- | --- | --- |
| MyAnimeList v2 | `https://api.myanimelist.net/v2` (OAuth: `https://myanimelist.net/v1/oauth2`) | Sign-in, identity, private lists, list edits, the account's own statistics (`anime_statistics`), and friends' public lists for the feed |
| Tenrai | `https://api.tenrai.org/v1` | Preferred catalog: search, seasons, rankings, details, relations, cast, reviews, themes, genres, stacks |
| Jikan Edge | `https://jikan.lucashdo.com/v1` | Catalog fallback, and the public page reads behind MyAnimeList's own |
| Jikan v4 mirror | `https://jikan.aarecords.tech/v4` (no key; 3 req/s, 60/min per IP) | Public user data read as data (snake_case v4) before any page: `users/{name}/friends`, `…/animelist`, `…/mangalist` (the whole list in one answer), `…/statistics` where the mirror holds the profile, and `…/favorites`. A profile whose statistics route answers 404 has its counts, mean score, episodes or chapters and days watched counted from the two lists — days as episodes watched times the title's runtime, the runtimes read from Tenrai's `anime?ids=` filter fifty ids at a time and kept for the session (`API.knownRuntimes`) |
| AniList | `https://graphql.anilist.co` (OAuth: `https://anilist.co/api/v2/oauth/authorize`) | Settings → AniList: sign-in and a **read-only** view of the account's lists, plus the next-episode schedule it publishes, which needs no session |
| MyAnimeList profile pages | `https://myanimelist.net/profile/{name}/`, `…/friends`, `…/favorites`, loaded by a hidden `WKWebView` | The fallback behind the Jikan v4 mirror and the provider: statistics (for the days only the page carries) and favorites |

Schema differences, confirmed with live read-only requests:

- **Tenrai** is Jikan-v4 compatible and uses **snake_case**: `data.mal_id`, `title_english`, `titles[]`,
  `images.jpg.large_image_url`, `pagination.has_next_page`, reviews with `mal_id`/`review`/`is_spoiler`/`tags`/`user` or Jikan Edge's `reviewId`/`reviewText`/`isSpoiler`/`tag`/`username`/`imageUrl`,
  `/external` = `[{name,url}]`, `/seasons/now` and `/top/anime` shaped like Jikan v4.
- **Jikan Edge** uses **camelCase** and wraps responses in `{data, meta}` with
  `meta = {cached, stale, refreshFailed, fetchedAt}`. Public list rows are
  `{malId, title, imageUrl, progress, score, status, total, updatedAt, startedAt, finishedAt, mediaType, username}`
  with `meta.pagination = {page, limit, count, total, hasNextPage}`; statistics are
  `data.anime.{totalEntries, watching, completed, onHold, dropped, planToWatch, daysWatched, episodesWatched, meanScore}`
  and `data.manga.{…, chaptersRead, daysRead, volumesRead}`; `userupdates` is
  `data.anime[] = {date, status, score, progress, total, entry:{malId, title, imageUrl}}`.
- **Tenrai does not serve user profiles.** `/v1/users/{name}/{statistics,favorites,friends,userupdates,animelist}`
  answers `404 ROUTE_NOT_FOUND` with “User profile endpoints (/users) are not part of this API”. Public user data
  has no cross-provider fallback today.
- `api.myanimelist.net/v2` answers **403 `forbidden` without a Bearer token**, so every MAL call in this app is
  authenticated; no public catalog data is read from MAL directly.

Applications reconcile these schemas through `Fields` (section 6.3).

## 6. Endpoint inventory

### 6.1 MyAnimeList (authenticated, serialized)

| Request | Purpose | Notes |
| --- | --- | --- |
| `POST /oauth2/token` | code exchange and refresh-token rotation | form-encoded, `client_id` on every call |
| `GET /users/@me?fields=id,name,picture` | account identity after launch and sign-in | |
| `GET /users/@me/animeΔlist`, `/mangaΔlist` (`Δlist` = `list`) | list pages | `fields=list_status{…},…`, `limit=100`, `offset=(page-1)*100`, `sort=list_updated_at`, `nsfw=true` |
| `GET /{anime,manga}/{id}?fields=my_list_status{…}` | single entry for the editor | |
| `PUT /{kind}/{id}/my_list_status` | create/update entry | form: `status`, `score`, `num_watched_episodes` or `num_chapters_read`, optional `num_times_rewatched`/`num_times_reread`, optional `is_rewatching`/`is_rereading` (a rewatch starts or ends with it, and a change that omits it leaves the flag alone), `start_date`, `finish_date`, `comments` |
| `DELETE /{kind}/{id}/my_list_status` | remove entry | |
| `GET /anime/suggestions?limit=24&fields=…` | none: the rail it fed was removed with `HomeScreen` | |

Field sets are assembled per kind in `API.titleFields(_:)` and `API.statusFields(_:)`; `ListDetails.changes(from:)`
sends only fields the user actually changed.

### 6.2 Catalog (Tenrai first, Jikan Edge fallback; `users/*` goes to Jikan Edge only)

| Path | Consumer |
| --- | --- |
| `seasons/now`, `seasons/upcoming`, `seasons/{year}/{season}` | Discover, Browse catalog |
| `top/anime`, `top/manga` with `filter=airing\|upcoming\|bypopularity\|publishing`, `type=movie\|manhwa`, `order_by`, `sort`, `nulls`, `page` | Discover shelves, Browse |
| `{anime,manga}?q=&page=` | search |
| `{anime,manga}?ids=…&limit=…` | batch English names for friend-feed rows (50 ids per request) |
| `{anime,manga}?genres=<id>` / `?producers=<id>` (+ `order_by/sort/nulls`, `q`) | genre, theme, studio and producer screens |
| `genres/{anime,manga}?filter=genres\|themes`, `producers?q=` | facet name → MAL id resolution |
| `{kind}/{id}/recommendations` | the title page's “Recommended” shelf |
| `{anime,manga}/{id}` | single-title lookup used to fill English names and missing posters |
| `{anime,manga}/{id}/full` | the whole title page in one payload: details, summary, relation groups and theme songs |
| `{anime,manga}/{id}/characters` | cast; main roles sorted first |
| `{anime,manga}/{id}/recommendations` | recommended shelf |
| `{anime,manga}/{id}/reviews?page=&spoilers=true&preliminary=true` | review shelf/list/reader |
| `{anime,manga}/{id}/stacks?page=&sfw=false&sfw-strict=false` | interest stacks that contain the title (25/page); Tenrai is the only source that serves it, so the client retries it rather than falling back, and with **Show Adult Content** on it asks for adult stacks explicitly, which the catalog otherwise leaves out. Off, `API.catalog` asks with `sfw=true` instead |
| `stacks/{id}?sfw=false&sfw-strict=false` | stack description, author, badges and entries, adult entries included with **Show Adult Content** on. A stack whose titles are all adult is not indexed at all: the title page and the stack page offer that one on MyAnimeList |
| `characters/{id}/full` | character biography, voice actors, appearances |
| `users/{name}/statistics` | profile statistics |
| `users/{name}/favorites` | favorite anime and manga |
| `users/{name}/friends` | friend list for the feed |
| `users/{name}/userupdates` | recent public activity |
| `users/{name}/{anime,manga}list?page=&limit=` | public lists (default 50/page; friend-entry scan uses 300/page for up to 10 pages) |

### 6.3 Field reconciliation

`Fields` decodes any JSON object into a dynamic-keyed container and exposes
`read<T: Decodable>(_ names: String...)` / `string(_ names: String...)` that try several keys in order (`try?`).
On top of that:

- `Title` reads the id from `mal_id | malId | id`; the English title from
  `title_english | titleEnglish | englishTitle | english_title | alternative_titles.en | titles[type=english]`;
  romaji from `title_romaji | … | titles[type=romaji] | title | name`; Japanese from
  `title_japanese | titleJapanese | title.native | titles[type=japanese]`; score from `score | mean`;
  count from `episodes | chapters | total | num_episodes | num_chapters`; artwork from
  `images.jpg.large_image_url | images.webp.… | images.large | main_picture | imageUrl | image | avatarUrl | avatar | picture`.
- `includesEnglishTitleField` marks rows as “sparse”; sparse rows without an English title set `needsTitleLookup`.
  Names are resolved in batches before a screen draws its page: `Store.resolveNames(in:)` groups the sparse titles
  by kind and asks `API.titleNames`, one Tenrai `ids` request per 50 titles with three chunks in flight, for the
  feed, the friend's list, the favourites rails of both profiles and a person's credits. A row still sparse after
  that, and every lone row in `PreferredTitle`, falls back to `API.resolveTitle`: one detail request per title,
  behind a 6-slot gate and one shared `Task` per id. `API` remembers every answer — the name, or the fact that the
  batch answered there is none — in `TitleNameCache`, so a title is asked about once per install instead of once
  per screen or launch. A person page passes `knownName`/`nameSettled` from its own batch, so a mangaka with 26
  credits costs one request instead of 26.
- `Title.displayName(for:)` is the single display rule for the stored language preference. It returns the
  Japanese name (`japaneseName`) for `Japanese`, the original (romaji) name for `Romaji`, the English name for
  `English`, and each falls back to whichever name the row does carry.
  `PreferredTitle`, list rows and sorting, title headers, interest-stack entries, review headers and editor
  prompts all use it, so a language change does not need per-screen conditions.
- A title page decodes its payload once into a `TitleFacts` value (`studios`, `producers`, `genres`, `themes`,
  `authors`, `serializations`), so the header and the information groups do not decode the same fields again on
  every body pass; the first paint from the cache decodes it there instead. `activityDate` reuses one formatter
  per format rather than allocating an ISO 8601 and a date formatter for every row it parses.
- The same multi-key pattern applies to `FriendUpdate` (`progress | episodesWatched | chaptersRead | …`),
  `ProfileStats`/`ProfileMediaStats` (`totalEntries | total_entries`, `onHold | on_hold`, …), `TitleReview`,
  `ListEntry`, `InterestStack` and `StackEntry`.

## 7. Authentication and session flow

1. **Client ID**: Info.plist `AniswiftMALClientID`. The repository ships one, and CI overwrites it from the
   `MAL_IOS_CLIENT_ID` secret when that is set. The app has no field for it: nothing is typed on the device, a build
   signs in with the ID it was built with, and a build without one says so from `SignInButton` instead of asking for
   it. The ID is checked as `^[A-Za-z0-9]{32}$`.
2. **PKCE**: 32 bytes from `SecRandomCopyBytes`, base64url-unpadded, used as `code_verifier` **and** `code_challenge`
   with `code_challenge_method=plain`; a second random value is the OAuth `state`.
3. **Authorize**: `ASWebAuthenticationSession` on the key window. Session, `code`, and redirect are validated
   strictly: scheme `org.aniswift.ios`, host `oauth`, empty path, no user/password/port/fragment, exactly one
   `state` equal to the generated value, exactly one non-empty `code`.
4. **Exchange**: `POST /oauth2/token` with `grant_type=authorization_code`, `code`, `redirect_uri`,
   `code_verifier`, `client_id`. Then `GET /users/@me` with the new access token to read the account.
5. **Persist**: session JSON (client ID, access/refresh token, expiry) in the Keychain
   (`kSecClassGenericPassword`, service `org.aniswift.ios`, account `mal-native-session`,
   `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). `sessionGeneration` rotates so stale work is dropped.
6. **Refresh**: before a private request when expiry is under 60 seconds, or after a 401 (then the request is retried
   once). A 400/401 from the refresh endpoint signs the user out with “Your MyAnimeList session expired.”
7. **Transport hardening**: MAL uses an **ephemeral** `URLSession` with a delegate that cancels every HTTP redirect,
   cookies disabled, 25-second timeout, JSON `Accept`. Private calls are chained through one queue so refresh-token
   rotation and list edits stay ordered.
8. **Sign-out**: deletes the Keychain item, bumps `sessionGeneration`, clears account state, list snapshot and
   friends-feed cache. Custom lists and settings remain on the device.
9. **AniList** is a second, read-only sign-in: its implicit grant opens `anilist.co/api/v2/oauth/authorize?client_id=…`
   `&response_type=token` in the app's own web sheet (`AniListSignInScreen`), because AniList sends the token to the
   redirect URL registered for that client ID, which need not be one this app can name. The sheet therefore reads the
   token from wherever the page lands: the navigation it is about to make (`decidePolicyFor`, a custom scheme it cancels
   instead of loading), the address it settled on (the fragment `#access_token=…&token_type=Bearer&expires_in=…`, or a
   query of the same shape), and the text of the auth-pin page, whose token is found as the JWT it is.
   `AniListCallback` parses all three. The client ID is the one the build ships in Info.plist
   (`AniswiftAniListClientID`, `58162`);
   the app has no field for it, so Connect uses the ID it was built with. The session (token, expiry, account id
   and name) is a Keychain
   item under account `anilist-session`. Nothing is written back to AniList: `MediaListCollection` is read through
   its GraphQL API and drawn in Settings → AniList. Both directions use AniList's 100-point score: a change is sent
   as `scoreRaw` (a MyAnimeList 8 is 80) and the lists are read with `score(format: POINT_100)`, because the plain
   `score` argument is taken in the account's own format and a POINT_10 account read the 80 as a full 10/10. A
   rewatch crosses as `REPEATING`, AniList's own state for one, so the mirror keeps the run rather than flattening
   it into Watching.
   The same endpoint also serves the countdown, and that half needs no session: `Page(media(idMal_in: …))
   { nextAiringEpisode { episode airingAt } }` answers fifty MyAnimeList ids in one request, and
   `AiringScheduleCache` keeps each answer for ten minutes **and writes it to `Aniswift-airing-schedules-v1.json`**, so
   a list draws “Episode 9 airs in 2 hours” on its first paint after a launch instead of a blank line; an entry older
   than ten minutes is asked for again with the saved one still on screen, and one whose episode passed more than a day
   ago is dropped when the file is written. A list of airing rows costs one request rather than
   one per row and a title page opened twice asks once. The countdown and the amber/green state of a list row read
   that schedule, because MyAnimeList publishes only a weekly slot — exact for a run without breaks, wrong by an
   episode for every break. The slot remains the fallback for a title AniList does not carry.

## 8. Caching and concurrency

| Layer | Behaviour |
| --- | --- |
| Catalog memory cache | 5-minute TTL keyed by resolved URL, 1 minute for `users/*` lists, friends and activity so user data refreshes on open; capped at 160 entries with oldest-first eviction; `refresh: true` bypasses reads but still writes. A title page also seeds `record` from `cachedDetail` so a revisit paints its summary and sections before the network answers. `hasCachedCatalog` lets Settings report catalog-only caches; `clearCatalogCache()` drops the dictionary and the saved detail files. |
| Saved title pages | `Caches/AniswiftDetailCache/<kind>-<id>-full.json`: the raw `anime|manga/{id}/full` body written after a successful catalog read (< 2 MB). Used only when the live request fails and nothing is in memory: the page paints the saved payload under a “Showing saved data” note with Retry, instead of an error or an empty screen. |
| In-flight de-duplication | one shared `Task` per catalog URL |
| Jikan v4 mirror cache | Answers kept 1 minute keyed by URL (`mirrorCache`), refusals remembered for the same minute (`mirrorMisses`), and list documents kept as bytes (`mirrorDocuments`, 8 entries) and decoded off the main actor by `API.decodeMirrorList`, so a profile's long list is neither downloaded nor parsed on every open. A profile's favorites that failed are not asked for again for 5 minutes unless the reader pulls (`favoritesFailedAt`), and the hidden web view's page loads time out at 12 s and remember a page that came back without its markers for a minute. |
| Title lookups | one `Task` per `Title.id`; a 6-slot `CheckedContinuation` gate limits concurrent Tenrai detail fetches |
| List snapshot | `Aniswift-lists-v1.json`: account + `[Kind: SavedList(items, page, more, needsReconciliation)]` |
| Friends feed | `Aniswift-friends-feed-v1.json`: account ID, friends, activity, checked count, history cursors, page |
| English titles | `Aniswift-title-names-v1.json`: `kind-id` → English name for rows a provider sends without one, plus the ids a batch answered as having none. Capped at 4000 names, written once per burst of resolutions, and dropped by Clear Cache. |
| Public profiles | `Aniswift-profiles-v1.json`: stats, favorites, favorite characters and people per user with **15-minute** freshness |
| Airing schedules | `Aniswift-airing-schedules-v1.json`: the next episode and its date per MyAnimeList id, with when each was asked for. Written after each batch, read when the app launches so an airing row draws its countdown at once, and pruned a day after the episode airs. Clear Cache leaves it: it carries no user data and expires within ten minutes. |
| Saved-data state | Per-profile and feed `PublicDataStatus` (stale flag, last failure, snapshot time). Public refreshes honour Jikan Edge `meta.stale`/`refreshFailed`, keep the previous snapshot on screen, and back off 15/30/60 s (three automatic attempts, reset by pull-to-refresh or Retry). |
| Custom lists | UserDefaults `aniswift.organization.v1.<accountID>` |
| Settings | UserDefaults `aniswift.settings.*`; Clear Cache does not touch them |
| Images | Kingfisher memory + disk, with `DownsamplingImageProcessor` sized from `GeometryReader` and `displayScale`; fades disabled under Reduce Motion; the friends feed and both list screens prefetch their first 30 posters through `View.prefetchingPosters(_:limit:url:)`, keyed on the row ids |

Concurrency patterns:

- The feed's activity and list pages are fetched and decoded off the main actor (`API.friendUpdates`,
  `API.friendListPage`): `Fields` wraps a decoder container and cannot leave the thread that decoded it, so the
  rows are built there and only values come back. Six friends are then six requests in flight instead of six
  tasks waiting to parse on the main thread, and the decoded rows are cached for the same one-minute lifetime.
- The saved snapshots are read off the main actor at launch: `Store.restore` and `connected` read
  `ListCache`, `FriendFeedCache` and `ProfileCache` in detached tasks, so the first screen does not wait for
  their JSON to decode, and the mirror's list documents are parsed the same way (`API.decodeMirrorList`).
- A profile's totals are published the moment they land (`Store.profileOutcome` awaits the statistics before the
  favorites and writes the snapshot at each step), and `AccountScreen` asks for the friends rail beside the
  profile instead of before it, so a profile draws its numbers while the slower reads are still in flight.
- Discover loads 10 shelves in batches of 3 task groups; the friend feed walks twelve friends at a time with six
  concurrent `publicUpdates` calls, in up to four groups per page, and then fills from four list pages at a time
  (twice) while the page is still thin, until it holds 30 rows or has walked every page it can reach — one
  friend answers with only a handful of updates, so a page built from one group looked empty; the title screen fans
  out up to 4 requests concurrently (`/full` and reviews always; characters and recommendations only when those
  sections are enabled), and the stacks follow the payload alone: they are the one section only the catalog source
  serves, and asked beside it they lost the turn. A failed stacks request is asked again once before the shelf
  reports a failure; friends'-activity scanning looks up 6 friends per batch concurrently.
- List sync re-fetches the whole loaded page range as a unit. A `listRevisions[kind]` counter aborts a sync if an
  edit lands mid-flight and sets `needsReconciliation` so the next page load re-syncs. Edits are applied
  optimistically.
- Every account-scoped mutation checks `accountGeneration`, so a sign-out cannot write into a new session.
- A friend-feed refresh resets `friendFeedPage` to 0 before incrementing, so the persisted page counter restarts
  with the refreshed snapshot instead of drifting upward across pull-to-refreshes.

## 9. Feature map

| Tab / screen | Reads | Writes |
| --- | --- | --- |
| Anime, Manga (`ListsScreen`) | cached list grouped by status (the groups a list starts with shut come from `Expand Sections on Launch`, and the two lists read the same switches), every page read on its own after the first one rather than a page per scroll (`loadWholeList`, up to 50 pages), search across loaded entries, and one **Sort and Filter** sheet — the order (title, recently updated, my rating, my progress, average score) with its direction spelled out, then status, format, entry-detail and year chips, the formats being the kind's own (TV and movies for anime, manga and novels for manga) — remembered per kind; a row for a title still on the air adds when its next episode is due, in amber while an aired episode is unwatched and green once the reader is caught up; signed out, one panel names the way in and the catalog; a list that has read every entry says so under its last row, the empty state appears only for a loaded, empty snapshot, and a filter or search that finds nothing offers the way out | swipe +1 episode/chapter, swipe remove, each with a six-second Undo, full editor |
| Discover | 10 shelves, per-kind search, genre and theme pages, catalog browser with season/year pickers and the companies and magazines catalogues, company pages for studios and producers, magazine pages with the manga they publish | — |
| Feed | two sections: friends (below), and MyAnimeList's news, a page at a time, each article with its categories, picture, time, author and comment count, a row opening the article in the app (its body read from the page: paragraphs with their links and italics, pictures that open full screen, and an embedded video that plays in the app; a MyAnimeList link in the text opens the app's own page for a title, a character, a person or a profile) with the article's page one safari button away in the app's web view for its comments, and, signed in, the same list carries the chapter and episode discussion topics the forum's chapter and episode pages list for the reader's own anime and manga, the ones posted in the last week, newest first with the articles, each opening on MyAnimeList; friends list, a friend's recent updates from MyAnimeList's own lists (`userupdates` behind them), older pages via persisted cursors, English-name backfill; keeps the saved feed with a “Showing saved data” note and retry when both fail | — |
| Profile | identity card (round portrait, the anime and manga totals on the line where the page's title has already named the reader, days watched and chapters read under a hairline as one small table), then one **Statistics** panel covering both kinds — the system's segmented picker, the totals that have values, a proportion bar drawn in the accent, the status counts between hairlines, and a shut row that still carries the titles and mean score — then friends, custom lists, favorites (anime, manga, characters and people) and About/version; saved snapshot stays visible with a note and retry when the public data cannot be refreshed; the appearance toggles decide which of those the page draws | sign in/out |
| Title | detail, relations, cast, recommendations, trailer, themes, interest stacks, reviews, friends' activity; an anime still on the air names its next episode in a band under the header — "Episode 9 airs in 2 days", from the episode AniList's schedule says is next, or counted from the weekly slot its payload carries when no schedule is known — and that slot (`AiringSlot`, in Japan's zone) is drawn in the series information as Broadcast; with **Show Adult Content** on, adult stacks are asked for, and one the catalog does not index opens on MyAnimeList from the page; tapping the header poster opens it full screen, and a manga's authors open their own page; header, content and information groups follow the Details Page settings, so a hidden section is never requested and one switch hides everything below the summary | add/edit/remove entry, mark completed, start a rewatch or reread (from the entry's status or the page's More Actions menu), quick status/progress/score, full editor (rewatch count, dates, notes ≤ 4000 bytes, custom lists, hide), share, open on MAL |
| Character | biography, whose `[Spoiler]` part stays behind **Show spoiler** until tapped (the markers are never drawn), member favorites, Japanese-preferred voice actors (each opening their own page), anime/manga appearances | — |
| Voice actor or mangaka (`PersonScreen`) | `people/{id}/full`: portrait, alternate names, birthday, member favorites, biography, voiced roles (main parts first, 12 then all) and anime/manga staff credits (8 then all); a role opens its character, a credit opens its title through `PreferredTitle`; both lists take their English titles from one batched `titleNames` request per kind, so a role row no longer reads the payload's romaji name. Opened from a character's voice actors and from the authors a manga's header lists | — |
| Friend profile | stats header, list buttons only for non-empty lists, recent updates, favorites, pull-to-refresh, and the friend's own friends as round portraits that open their profiles (`users/{name}/friends`) | — |
| Friend's anime or manga list | `users/{name}/{kind}list` read to its end in batches of four 100-row pages, grouped by status (completed/on-hold/dropped collapsed), the loaded count against `meta.pagination.total` while it reads, a retry for the page that failed, the friend's score drawn with a star under the status and progress, and a search over the loaded titles by any of the names they carry (every group opens itself while it searches) | — |
| Settings | `@AppStorage` preferences, cache sizes, version and service credits; the AniList session and its read-only lists | accent, language, link handling, score prompt, launch screen, tab bar, the five launch-section switches, the Face ID lock and its timer, 34 detail toggles, 8 profile toggles, the AniList sign-in, cache and search-history clearing |
| Home Screen and Lock Screen widgets | the App Group snapshot the app writes: the three most recently updated rows of each kind and the account's totals, the posters the provider fetches while it builds the timeline, and the next episode AniList publishes for each anime row, drawn as "Episode 7 airs in 3 days" in green once caught up and amber while behind; **Last Updated Anime** and **Last Updated Manga** as medium cards drawing the newest row, each also on the Lock Screen (a progress ring in the circular slot, two lines in the rectangular slot, one line beside the clock, vibrant with no card colour and no button), **Next Episode** as its own widget with one row small, that row with a bigger picture medium and three rows large, and **Profile Statistics** with its four totals on the Home Screen (two small, four medium and four large) and the anime and manga counts on the Lock Screen, as two lines or one | one episode or chapter from a row's **+1**, straight to MyAnimeList, with the shared snapshot moved in step |

Design system: black canvas, forced dark scheme, shared `LedgerLayout` metrics, one `LedgerShelf` carousel for
every rail, one `LedgerViewAll` link across shelves, a configurable
tint (White default; eight other accent choices), Liquid Glass on iOS 26 with material/bordered fallbacks,
`ViewThatFits` and adaptive grids for accessibility sizes, an empty state as the system's `ContentUnavailableView` through `LedgerEmpty`,
`.sensoryFeedback` on controls plus the root's success and error feedback (driven by `Store.successSignal` and
`failureSignal`), `SkeletonBlock` first-load placeholders on title pages,
lists, Discover and the feed, `plainMessage` for every failure sentence, VoiceOver labels and hints throughout,
and an in-app `SFSafariViewController` whose controls use the selected accent.

Three `Palette` edges carry every boundary instead of the 8–20% white each view used to pick, and each holds a
light and a dark value: `hairline` (34% white on the black, 42% black on the white) for posters, capsules
and dividers, `border` (46% / 56%) for an active or selected control, and `fill` (12% / 8%) behind a chip, which
needs no boundary. The 8–14% white measured about 1.3:1 against the canvas and the 22% that replaced it about
2.05:1 against a surface, both short of the 3:1 non-text floor an edge that carries a boundary has to clear; 34%
reaches it on either surface, and 46% keeps a chosen control at about 4.5:1. The light values are their mirrors,
so an edge reads on the white canvas and on a card above it. A shelf tile presses through
`LedgerTileButtonStyle` (a 0.97 scale and a dim, no layout shift, none of it under Reduce Motion), reads as one
VoiceOver element with its score named out of ten, and its poster width follows Dynamic Type up to 1.4× through
`@ScaledMetric`, so text and artwork scale together. Any section that fails to load says so and retries in place —
the reviews shelf, characters, recommendations and interest stacks on a title page, and the poster viewer — instead
of vanishing or closing on a stray tap: the viewer zooms on a double tap while its glass X is the only dismiss.

The shell follows the platform: the five tabs become the iPadOS 18 sidebar (`sidebarAdaptable`) and can be
reordered; a locked app covers the page until Face ID, Touch ID or the passcode answers, and while it is not
active a cover keeps the page out of the app switcher; a Twitter, Instagram or Facebook link opens its app when it is installed and its page when it is not, while
every other link keeps the browser chosen in Settings, and a handle is a link only on a line that names one of them; a poster's long press opens a peeking menu — progress, MyAnimeList and Share — over the poster itself;
a removal or a step is a swipe and a six-second **Undo** bar rather than a question, the bar naming the row and
the value it now holds; a Refresh control in the list's, Discover's and the Feed's bar reads the page again, so
a reader who is not at the top has the same way in, and four controls answer a hardware keyboard — Command-1
through Command-5 for the tabs, Command-R for that refresh, Command-E for a title's editor and Command-Shift-F
for a list's Sort and Filter; an unsaved editor blocks the drag down
and asks before its X discards it; sign-out is a plain row, red being kept for actions that destroy something; an
empty state offers the step out of it (Refresh, Sync AniList, the catalog when a list is still empty); a search
field offers the six queries kept on the device (`searchRecents`); and every group heading is the app's own
`ListStatusHeader`. A list is ordered and narrowed in one sheet (`ListFilterSheet`): the sort in a menu, a round
control that turns it around, the direction spelled out under it, and chips that say they are on with a checkmark
as well as a fill — so the sheet reads in any accent and for a reader who cannot separate two greys — with every
choice remembered per kind and a Reset back to everything kept. Genre, tag and country chips are absent on purpose:
a list row carries no genres, so each of those chips would need a detail request for every entry. Settings is a
list of titles: a row says what it opens or sets and nothing more, its sections are headings alone, and the screen
that explains the app rather than setting it — About — sits under AniList and above Sign Out; a connection that failed,
or a build without a client ID, says so in its section's footer, so no row gains a line under it. A failure is the same
notice panel as a saved-data note (`LedgerProblem`), with one sentence and one retry, so every screen reports the
two conditions it can be in with one look; the failure the app itself reports is that same panel at the bottom edge
(`LedgerFailureBar`) with a Dismiss, so a change that never reached MyAnimeList is read where the reader still is,
and it is spoken when it arrives instead of stopping the screen in a dialog. A person reads as a person rather than a poster: a round portrait with
the hairline every picture carries and the handle under it — on a friend's tile and on the profile's own card —
while a favorite character or person keeps a poster's corners. A profile's card opens on its two totals, and your
own profile leaves the name out because the page's title already carries it while a friend's card names them inside
the page; the two durations share a line under a hairline, each taking half of it, so the card reads as one small
table. Its statistics are one panel for both kinds, chosen between with the system's own segmented picker rather
than a switch drawn by hand, its bar drawn in the accent at five strengths instead of the system's status hues, its
counts separated by hairlines, and its shut row still naming the titles and the mean score. The card and the panel are
the system's own container fill, the same as every other card on the page. A title page's header draws a number
only
where it has a value, never an em dash under the label; its figures, studios and original title sit under the name
as one quiet band of small type, so the poster and the name are the opening and the status, progress and score
controls start the page below it. Thumbnails, the score sheet's star and the shelves' posters
follow Dynamic Type, and `LedgerLayout` names the corner scale — `rowRadius`, `posterRadius`, `panelRadius` — which
every view uses: a panel's corner is the `panelRadius` one wherever it is drawn, through `ledgerPanel`. A number is written in the app's own English convention — a period before the decimals, a comma
between thousands (`Double.ledgerDecimal`) — so a mean score reads "8.40" on a device that would otherwise write
"8,40". A
search that finds nothing offers its next step: MyAnimeList's own search, a cleared search field, or the top rated
shelf.

## 10. Settings and personalization

All preferences are stored in `UserDefaults.standard` under `aniswift.settings.*` and read with `@AppStorage`,
so a change updates open screens without a restart. The 34 Details Page toggles are the exception: a title page
reads them once into a `DetailPreferences` value per kind and refreshes it on `UserDefaults` changes, instead of
asking `UserDefaults` thirty-four times on every body pass. They are **device-wide**: switching MyAnimeList accounts or
signing out does not reset them, and they never sync.

| Preferences | Preference | Key | Default | Effect |
| --- | --- | --- | --- | --- |
| Accent Color | `accent` | `White` | `.tint` at the app root, controls, links, highlights and the in-app browser's controls. Choices: White, Blue, Red, Green, Brown, Cyan, Gray, Purple, Mint. Every choice holds a light and a dark value, so White draws black in the light appearance and a light blue darkens on the white canvas; the settings swatch keeps the dark shade in both so the row reads the same. The selection ring/checkmark animation is skipped under Reduce Motion. |
| Appearance | `appearance` | `System` | System follows the device, Light or Dark fixes it: `.preferredColorScheme(AppearanceChoice.scheme)` at the root is the only read. `Palette` holds a light and a dark value for every token of its own and the system's `secondarySystemBackground` for every container's fill, so a view states a token and the appearance decides the colour; hairline and border clear the 3:1 and 4.5:1 floors on both canvases. The poster viewer and the trailer stay black in both, because a picture is what they show. |
| Preferred Title Language | `titleLanguage` | `English` | Display-only name choice through `Title.displayName(for:)`: English (the default), Romaji, or Japanese from `title_japanese` / AniList's `native`. Each falls back to the name the row does carry, and the English lookup runs only for an English preference. Used by title pages, `PreferredTitle` tiles/rows, list sorting, stack entries, review headers/reader and editor prompts. List search matches any of the three names. |
| Show Adult Content | `showAdultContent` | `true` | The provider's own `sfw` filter on every catalog request: while it is off, `API.catalog` drops any `sfw`/`sfw-strict` the caller passed and adds `sfw=true`, so search, Discover, facets, shelves, relations, recommendations and interest stacks answer with the safe copy, and the title page's MyAnimeList stacks link is hidden. The catalog cache is cleared when the switch changes, so the last answer cannot outlive it. MyAnimeList's own list, feed and profile are not filtered, because a list row carries no rating. |
| Expand Sections on Launch | `launch.<group>` | Watching and Planned on | One switch per list group, shared by both kinds: `LaunchSection.collapsed(for:)` reads them when a list is built, so a group that is on starts open and one that is off starts shut and can still be opened by hand for that visit. The five keys are `aniswift.settings.launch.watching`, `.completed`, `.onHold`, `.dropped` and `.planned`; MyAnimeList's statuses are the only groups a list has, so there is no switch for On Deck or Caught Up. A group opened by hand is not remembered. |
| Lock with Face ID / Passcode | `lockEnabled` | `false` | The app starts locked when it is on: `LockScreen` covers the page until `LAContext().evaluatePolicy(.deviceOwnerAuthentication)` answers, and that policy accepts Face ID, Touch ID or the device passcode, so a device without a biometric still unlocks. `NSFaceIDUsageDescription` in `Info.plist` is what allows the prompt at all. |
| Auto Lock Timer | `lockDelay` | `0` | The seconds the app may spend in the background before it locks: 0 (immediately), 30, 60, 120, 300, 600 or 1800. `background` records when the app left and locks at once for 0; `active` compares the two and locks when the timer ran out. The chosen timer is a checkmark in `LockSettingsScreen`. |
| Open Links In-App | `openLinksInApp` | `true` | `OpenURLAction` presents http(s) links in `SFSafariViewController`; if no foreground scene can present it, the action returns `.systemAction` so the link still opens. |
| Ask for Score After Watching an Anime | `askForScore` | `true` | In `ListEditor`, a transition to `completed` with rating 0 opens the score prompt; the editor skips entries already completed, and the prompt never opens from the score sheet itself. The title's Mark completed action asks whenever the update is completed and the entry still has no score. Anime only. |
| Enable Preferred Launch Screen | `preferredLaunch` | `false` | `AniswiftApp.init()` chooses `launchTab` instead of `lastTab` for the initial tab. |
| Preferred Screen | `launchTab` | `anime` | Anime, Manga, Discover, Feed or Profile. |
| Last Used Tab | `lastTab` | `anime` | Written whenever the selected tab changes; used when preferred launch is off. |
| Tab Bar Behavior | `tabBarBehavior` | `never` | iOS 26 only: `never` (always visible) or `onScrollDown` (`.tabBarMinimizeBehavior`). |

Details Page toggles use `aniswift.settings.details.<anime|manga>.<section>` and all default to `true`. There
are 18 anime keys and 15 manga keys (33 total):

| Group | Section keys | UI |
| --- | --- | --- |
| Sections | `sections` | One switch that hides everything under a title's summary — information, background, related titles, characters, recommendations, stacks, trailer, theme songs, friends' activity and reviews — and skips the requests those sections make |
| Header | `header.poster`, `header.score`, `header.rank`, `header.popularity`, `header.creators` | Poster, average score, MAL rank, popularity, studios (anime) / authors (manga) |
| Content | `characters`, `trailer`, `related`, `source`, `openings`, `endings`, `recommendations` | Character list, trailer, related titles, source, openings, endings, recommendations; trailer/openings/endings are anime-only and the manga screen omits them |
| Information | `info.series`, `info.alternatives`, `info.genres`, `info.themes`, `info.creators` | Series information, alternative titles, genres, themes, studios and producers (anime) / serialization (manga) |

`source` is rendered inside the Series Information block, so hiding Series Information also hides the source line.
The summary stays visible regardless of settings. “Show Sections Below Summary” hides everything under it —
background, interest stacks, friends' list activity and reviews included — and stops their requests; the
per-section toggles then change what it leaves visible.

Profile toggles use `aniswift.settings.profile.<section>`, default to `true`, and are read the same way through
`ProfilePreferences` (8 keys):

| Group | Section keys | UI |
| --- | --- | --- |
| Appearance | `friends`, `days`, `anime.statistics`, `manga.statistics`, `favorite.anime`, `favorite.manga`, `favorite.characters`, `favorite.people` | Friends shelf, days watched in the header, the anime and manga statistics, and the favorite anime, manga, characters and people shelves; the friends shelf is the only one that costs a request (`users/{name}/friends`) and it is skipped while hidden |

Clear Cache (`CacheRow`) clears `ImageCache` memory and disk, `URLCache.shared`, and `API.cached`. It does not
touch the Keychain session, list/feed/profile snapshot files, custom lists or any preference. The row shows the
combined image-disk and URL-cache size, or “Catalog responses cached” when only the in-memory catalog cache
remains. In-flight catalog requests are not cancelled, so a request that completes just after clearing can
repopulate an entry.

Clear Search History (`SearchHistoryRow`) drops `aniswift.settings.recentSearches` and nothing else: not the
cache, the Keychain session, a snapshot file or a preference. It asks first, and the row counts the searches it
would drop, or says none are kept.

## 11. CI and release

`Build Aniswift IPA` runs on pushes to `main`, on tags matching `ios-v*`, on pull requests touching `ios/**` or
the workflow, and manually with a `signed` flag. A newer push of the same branch cancels the run it supersedes;
pull requests never publish.

1. `format` (macos-15) selects Xcode 26 and runs `swift-format lint --strict` on the Swift files changed against
   the pull-request base (or the push `before` SHA). It skips when there is no usable base, and it skips the files
   listed in `UNFORMATTED` (`TitleScreen`, `CatalogScreens`, `SettingsScreen`, `Store` and `API`), which predate the
   formatter and have never been formatted in bulk. It is advisory twice over: it is not in the `ipa` job's `needs`,
   and a finding is reported as a warning with the formatted copy of each file attached as the `swift-format`
   artifact, so the run itself stays green. Once the tree is formatted, `exit 1` at the end of the lint step and one
   entry in `needs` turn it into a gate.
2. `test` (macos-15) selects Xcode 26 and the newest available iPhone simulator, runs `xcodebuild test` for the
   `Aniswift` scheme (arm64, signing disabled) against the six suites in `AniswiftTests`, and uploads the
   `.xcresult` when the run fails. The Swift package cache is restored between runs.
3. `ipa` (macos-15) needs `test`. The test result is advisory until the repository variable `TESTS_GATE` is `on`;
   after that a failing suite blocks the IPA. The job builds **one** tree — the tip of the push, the tagged
   commit or the pull request — selects Xcode 26, injects `MAL_IOS_CLIENT_ID` into Info.plist for every build
   that is not a pull request after validating 32 alphanumerics, then archives unsigned
   (`CODE_SIGNING_ALLOWED=NO`) and zips `Payload/` into `Aniswift-Unsigned.ipa`. The `signed` path runs
   `ios/build-signed.sh`: temporary keychain, Ad Hoc profile validation (registered devices, no
   `get-task-allow`, explicit App ID), team/bundle derived from the profile, manual `Apple Distribution` signing,
   `release-testing` export.
4. `release` publishes the IPA on the `ios-v*` tag that triggered the run, idempotently uploading the asset if it
   is missing. A branch push publishes nothing.
5. `nightly` needs `ipa` and runs only for a push to `main`: it downloads `Aniswift-Unsigned.ipa`, renames it to
   `Aniswift-Nightly-Unsigned.ipa` and publishes it to one rolling prerelease tagged `nightly`, whose tag moves to
   the built commit on every run. The asset name never changes, so the download link is stable; the release notes
   list the commits since the previous nightly, read from the tag before it moves. Because `releases/latest` skips
   prereleases, the stable download stays the newest `ios-v*` tag. While `TESTS_GATE` is off a red suite still
   publishes a nightly — that is what the channel is for — and setting the gate stops it.

A build used to be produced for every first-parent commit in a push and published as a prerelease per commit.
That multiplied macOS runner minutes by the commit count and made the release list unreadable, so the matrix and
its `commits` job are gone: one push is one build, and a release is a tag.

## 12. Risks and gotchas

1. **Tests cover the model and the store, not the screens.** Six Swift Testing suites cover `Fields`, `Title`
   parsing, activity-date heuristics, stack-link parsing, the store's list sync and failure reporting, the
   friend-feed cursor bookkeeping and the OAuth callback validation; there are no UI or live-network tests. The
   test job is advisory until `TESTS_GATE=on`, and the format job is still not a dependency of the IPA job, so
   style regressions can ship.
2. **Third-party proxies on the critical path.** Tenrai serves the catalog; Jikan Edge serves the catalog fallback
   and `users/*` (Tenrai rejects `/users/*` with `404 ROUTE_NOT_FOUND`). Jikan Edge's profile routes
   (`/users/{name}`, `/statistics`, `/friends`, `/favorites`) answer 502 `UPSTREAM_SUSPICIOUS`, so the app reads
   around them: friends, lists, statistics and favorites come from the Jikan v4 mirror
   (`jikan.aarecords.tech/v4`), which serves them as data; the profile pages through the hidden `WKWebView` stand
   behind the mirror; the feed's activity and lists come from MyAnimeList's own API with the account's token, and
   from Jikan Edge's list rows when that API refuses. The mirror's `statistics` route answers only for profiles it
   already holds and its `favorites` and `full` routes answer 404. The app keeps the last
   profile snapshot and friends feed on screen with a “Showing saved data” note, surfaces
   `meta.stale`/`refreshFailed`, and retries with 15/30/60 s backoff, but no alternative provider for public user
   data exists.
3. **Three catalog endpoints have no caller.** Discover owns the seasonal and ranked rails (`seasons/now`,
   `seasons/upcoming`, `top/anime?filter=airing|upcoming`), so only `recommendations/anime`,
   `recommendations/manga` and `anime/suggestions` are unused. Reviving them means a real surface, not restoring
   the removed `HomeScreen`.
4. **Global serialization of private requests** (`API.privateQueue`) means a slow list refresh delays an edit.
   Intentional for token ordering, but it is the main latency coupling in the app.
5. **Pagination is inferred** for public data (`hasNextPage` → `pagination.total` → `rows.count == limit`); MAL lists
   assume 100/page. A friend's list is read at 100/page in batches of four pages, and the batch ends when a page
   reports no more or repeats rows it already answered, so a page that stops advancing cannot be asked for forever.
   `friendEntry` reads MyAnimeList's own lists first, one request a kind, with `userupdates` behind them.
6. **English titles for user lists.** Jikan Edge list and activity rows carry no English title. Every screen that
   draws a page of them resolves the names in batches of 50 through Tenrai's `{kind}?ids=` filter before it
   publishes the rows, and `API` remembers each answer — the name, or the fact that the title has none — in
   `Aniswift-title-names-v1.json`, so a second visit costs no request at all. A lone row still resolves through a
   detail request. The preferred-language setting affects display only, not what is fetched or stored.
7. **Date parsing is heuristic** (`Store.activityDate`): ISO8601, ISO8601 with fractional seconds, `yyyy-MM-dd`,
   `MMM d, yyyy`, `MMM d, h:mm a`, `MMM d`, then “today”/“yesterday”. `defaultDate = Date()` can assume the
   current year, and the “future date means last year” rollback only applies to year-less formats.
8. **Silent degradation.** Because almost every field read is `try?`, a provider schema change yields empty
   sections rather than an error, and “no data” is indistinguishable from “failed request”.
9. **Device-local state.** Custom lists, hidden titles, saved snapshots and every setting live on the device.
   Settings are app-wide rather than per account, survive sign-out and are not restored by MyAnimeList.
10. **Mixed session usage.** Catalog requests use `URLSession.shared` (cookies and HTTP cache shared across
    providers) while MAL uses an ephemeral, redirect-blocked session.
11. **`ListEntry.updated` falls back to the current time** when a provider omits `updated_at`, which can misorder
    the “recently updated” sort.
12. **Client ID is public in distributed builds.** The README states that a bundled ID is readable from an IPA;
    tokens stay in the Keychain.
13. **Xcode 26 is mandatory in CI** even for the iOS 17 target, so older runner images cannot build the app.
14. **No background refresh.** Data refreshes on view tasks, pull-to-refresh, the 5-minute title-detail TTL, the
    1-minute `users/*` TTL and the 15-minute profile freshness window only.
15. **The sections switch stops the requests, not the `/full` payload.** With “Show Sections Below Summary” off,
    a title page hides every section under the summary and skips the requests they make — characters,
    recommendations, reviews, stacks and the friends scan included — and one section's own toggle does the same
    for its request. The `/full` payload and the header toggles always run.
16. **Clear Cache does not cancel in-flight work.** `catalogRequests` is left intact, so a response that arrives
    after clearing can be cached (and its detail JSON re-written) again immediately. It also measures only
    image-disk and URL-cache bytes, not the in-memory catalog dictionary or the saved title pages.
17. **Snapshot writes leave the main actor.** Each successful `anime|manga/{id}[/full]` response, list page, feed
    page and profile refresh is encoded where the value lives and handed to `SnapshotWriter`, one serial utility
    queue that also orders a removal behind the writes before it. Encoding a large snapshot still costs the actor
    that holds it a millisecond or two, and the write is best-effort: a failed write leaves the previous snapshot.
18. **A failed feed page keeps its cursor.** `advancedHistoryCursors` consumes only the cursors whose page
    answered, so a Jikan Edge failure delays a friend's older pages instead of dropping them for the session.
    A page that cannot be read also sets `feedPageStalled`, which stops the feed asking for a page that will not
    arrive until the reader refreshes; a batch that answers with nothing this feed can show still advances the
    page counter, so pagination continues instead of stopping silently. A page that recent activity cannot fill is
    filled from those list pages before it is drawn, and `openFeed()` refreshes a saved page older than ten
    minutes, so a thin snapshot from an earlier run cannot keep the feed short for good.
19. **A title page scans a bounded set of friends.** Friends' list activity checks at most 18 friends per title
    page (`TitleScreen.friendScanLimit`), and each friend costs one read of MyAnimeList's own lists
    (two requests, anime and manga): the row shows their
    recent activity, not the whole list, so a friend who liked the title long ago is not in it. Every other friend
    is still reachable from the feed and their profile.
20. **The nightly asset is overwritten in place.** `Aniswift-Nightly-Unsigned.ipa` keeps its name so the download
    link is stable, which means a rebuild replaces it under the same URL: a cached or CDN copy can still hand out
    the previous nightly, and the build number in About is how two of them are told apart.
21. **Search is the system's field on each screen, so its placement decides when it shows.** The lists and Discover
    put a `.searchable` field in the navigation bar drawer in `.always` mode, Browse catalog uses the default
    drawer, and the facet screen's producer view uses the toolbar field on iOS 26 and the drawer below it. There
    is no one shared search control, and Discover carries its anime/manga switch in a segmented row above the
    results while a search is active, because a scope bar is not used.
22. **The trailer player lives or dies by its referrer.** YouTube's embedded player refuses an app's web view
    with “Error 153 — Video player configuration error” unless the request carries a `Referer` whose host is the
    app's own bundle id (`https://org.aniswift.ios`, sent by `TrailerWebView` with the matching `origin` player
    parameter), because a web view sends no referrer by default and Google marked the complaint “Won't fix”. A
    video that still refuses the embed, or one whose owner disabled embedding, can only be watched through the
    player's YouTube link, which is why that link sits on the screen.
23. **The AniList token is read off a page, not a redirect the app registered.** AniList sends the implicit grant's
    token to the redirect URL configured for the client ID the build ships, and that URL may be a scheme this app does
    not own or a page it cannot load. `AniListSignInScreen` therefore reads the token out of the navigation, the
    address or the page's text, which an app-owned redirect would not need — but a client ID whose redirect is the
    auth-pin page needs the reader to finish that page, and a token that page prints in a shape neither `access_token=`
    nor a JWT is not found at all. The client ID itself is the part that has to be right.

24. **A widget's +1 needs the token outside the Keychain.** An interactive widget button runs in the extension's own
    process, and an extension cannot read the app's Keychain item without a keychain access group whose name is only
    resolved at signing. The app therefore writes the access token into the App Group container — protected until the
    device is first unlocked, removed at sign-out — and the widget sends the update with it. The Keychain stays the
    app's copy; this one exists for the button alone, and it is the one place a token leaves the Keychain.

25. **The App Group is read through a private symbol.** `SecTaskCopyValueForEntitlement` is not public API: the app
    looks it up with `dlsym` and falls back to its own group when the symbol is missing, so a future iOS drops the
    feature rather than crashing the app. No App Store review would accept it, which is why it sits behind that
    fallback and only matters for a build whose signature carries a group of its own.

26. **A catalog answer is kept in the store for the session.** `Store.catalogAnswer(_:)` holds the last page each
    request gave, so a screen rebuilt while its request was in flight draws the rows that arrived for it. The cost is
    a session-long copy that a failed pull does not replace: a page can be drawn from an answer that is minutes old,
    which is why a pull still asks the provider and why a failure is reported in place rather than by emptying the
    page.

## 13. How this analysis was produced
- Every Swift file, `Info.plist`, the Xcode project and scheme, both READMEs, `ios/build-signed.sh`, the workflow,
  `.swift-format` and `.gitignore` were read in full; the file map line counts come from `wc -l`.
- Settings were checked against their actual read sites: `@AppStorage` keys in `TitleScreen`, `AniswiftApp` and
  `SettingsScreen`, the title-language helper in `Models`, and the cache/`InAppBrowser` paths.
- Live APIs were called read-only (no authentication, no writes) to confirm provider split, response envelopes,
  JSON key casing and pagination fields:

  ```text
  api.tenrai.org/v1/anime/1                 200  Jikan-v4 snake_case payload
  api.tenrai.org/v1/top/anime               data[] + pagination.has_next_page
  api.tenrai.org/v1/anime/1/reviews         data[] with mal_id/review/is_spoiler/user
  api.tenrai.org/v1/anime/1/stacks          data[] + pagination (25/page)
  api.tenrai.org/v1/stacks/1                data{}
  api.tenrai.org/v1/genres/anime            data[]
  api.tenrai.org/v1/anime/1/external        [{name,url}]
  api.tenrai.org/v1/characters/1/full       data{}
  jikan.lucashdo.com/v1/anime/1             200  camelCase payload + meta
  jikan.lucashdo.com/v1/users/xinil/statistics   data.anime/… camelCase
  jikan.lucashdo.com/v1/users/xinil/userupdates  data.anime[] + meta.cached/stale/fetchedAt
  jikan.lucashdo.com/v1/users/xinil/animelist    data[] + meta.pagination.hasNextPage
  api.tenrai.org/v1/users/xinil/*           404  ROUTE_NOT_FOUND, user endpoints not offered
  api.myanimelist.net/v2/anime/1            403  forbidden without a Bearer token
  ```

- Not verified: compilation, SwiftUI rendering, Keychain/OAuth round-trip, settings persistence on device,
  signing and the CI workflow's actual runs.
