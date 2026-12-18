# Aniswift

Aniswift is a native anime and manga tracker for iPhone and iPad. Browse the catalog, track progress on
MyAnimeList, follow friends’ public activity, and read title reviews and interest stacks in the app. It is
built with SwiftUI and talks directly to public APIs — there is no backend, account system, or database of
its own.

## Features

- **Welcome tour** — the first launch opens on a short tour of the menus: Anime and Manga, Discover, the Feed, the
  Profile and the Settings, one page each, with what it holds and what you can do there. The tour is skipped at
  any step and plays again from **Settings → About**.
- **Anime and Manga lists** — status groups, a Sort and Filter sheet for the order, direction, status, format
  and entry filters, search, pagination, swipe-to-update progress, swipe to
  remove, a full editor for scores, repeat counts, dates, notes and custom lists, and a way to start a rewatch of a
  completed title.
- **Discover** — seasonal and ranked shelves, per-kind search, genre and theme pages, company pages for studios and producers, and the magazines and companies catalogues.
- **Title pages** — summary, metadata, relations, characters, recommendations, trailer, theme songs, reviews,
  interest stacks, and friends’ list activity, plus the countdown to the next episode of an anime that is still
  on the air, taken from the schedule AniList publishes. A row of an airing anime carries the same line, in amber
  while you are behind and green once you have caught up. Tapping a poster shows it full screen, where it zooms on a
  double tap or pinch and closes from the glass X. Characters open their own
  profile, their voice actors and a manga’s authors open a page of their roles and staff credits.
- **Feed** — two tabs: friends' public updates from MyAnimeList, paged as you scroll through recent updates and
  older entries (with native friend profiles: statistics, favorites, recent activity and the friend's own friends),
  and MyAnimeList's **News**, the list the official app opens its home feed on — each article with its categories,
  its picture, its time, who posted it and its comment count; a row opens the article in the app, its text, pictures
  and video read from the page — a MyAnimeList link in the text opens its own page in the app, a picture opens
  full screen, and the video plays in the app — with the article's page a safari button away, opening in the
  app's web view, for its comments.
  Signed in, the same list also carries the chapter and episode discussion topics of your own anime and manga the
  official app draws, posted in the last week, newest first with the articles, each opening on MyAnimeList in the
  app's web view.
- **Profile** — account statistics, friends, public favorites (anime, manga, characters and people), custom
  lists, and a share link to the MyAnimeList profile.
- **Home Screen and Lock Screen widgets** — **Last Updated Anime** and **Last Updated Manga**, a medium card
  with the newest title's poster, a progress bar, the count and a **+1** that updates MyAnimeList without opening
  the app; **Next Episode**, in every size, with the countdown to each airing anime's next episode; and
  **Profile Statistics**, which draws the account's totals — the four on the Home Screen, the anime and manga
  counts on the Lock Screen. The Lock Screen layouts use the system's vibrant rendering.
- **Settings** — appearance (System, Light or Dark), accent color, preferred title language, an adult-content switch, in-app link handling, a post-completion
  score prompt, preferred launch screen, which list groups open first, a Face ID or passcode lock with its timer, iOS 26
  tab-bar behavior, cache and search-history clearing, per-kind control over what a title page
  shows (including one switch that hides everything below its summary), profile appearance switches, an AniList
  sign-in with its lists read-only, plus About Aniswift and sign out.

## Requirements

- iPhone or iPad running iOS 17 or newer.
- Xcode 26 and the iOS 26 SDK to build from source.
- A MyAnimeList API application with the redirect URL `org.aniswift.ios://oauth` for sign-in. The build carries an
  iOS Client ID in `Info.plist` (`AniswiftMALClientID`), which CI overwrites from the `MAL_IOS_CLIENT_ID` secret when
  one is set: the app has no field for it, so a build signs in with the ID it was built with.
- No AniList app is needed for the read-only AniList section: the build ships a client ID, and you can put your
  own in `Info.plist` (`AniswiftAniListClientID`) instead.
- The Home Screen widgets share an App Group with the extension. The build reads the App Groups its code signature
  carries and uses the first that opens, so a certificate's own group works without being written into the app;
  the app's own `group.org.aniswift.ios.shared` is the fallback when a signature cannot be read.

## Data sources

| Source | Used for |
| --- | --- |
| MyAnimeList | OAuth sign-in, private lists and list edits, the reader's own statistics, and friends' public lists for the feed and their recent updates |
| Jikan v4 mirror | Profiles read as data: friends, lists, statistics (counted from the lists when the statistics route does not hold the profile) and favorites, before any page is asked |
| MyAnimeList pages | The statistics and favorites fallback behind the mirror, loaded by a web view's engine from the profile and favorites pages |
| Tenrai | Preferred catalog source for search, rankings, details, reviews and stacks |
| Jikan Edge | Catalog fallback, a friend's list rows for the feed's dates, and the friends list behind the mirror |
| AniList | Settings → AniList: sign-in and a read-only view of the account's lists |
| Device storage | Keychain tokens, list and feed snapshots, cached images and responses, preferences |

## Documentation

- [iOS setup, features and release guide](ios/README.md)
- [Product record: users, purpose and principles](docs/PRODUCT.md)
- [Architecture and API analysis](docs/ARCHITECTURE.md)
- [Interface reference: tokens, components and interaction rules](docs/DESIGN.md)
- [UX evaluation: what holds and what is missing](docs/evaluation-aniswift.md)
- [Decision log: each choice, its reason and what it rejected](docs/decisions.md)
- [iOS releases](https://github.com/jacobxhoang/aniswift/releases)

## Releases

| Channel | What it is | Download |
| --- | --- | --- |
| Nightly | The tip of `main`, rebuilt into one rolling prerelease on every push | [Aniswift-Nightly-Unsigned.ipa](https://github.com/jacobxhoang/aniswift/releases/download/nightly/Aniswift-Nightly-Unsigned.ipa) |
| Stable | A tagged build, published on `ios-v*` | [Releases](https://github.com/jacobxhoang/aniswift/releases) |

Both are unsigned device builds: sign one with your own profile, or import it into a sideloading tool, before
installing it on an iPhone or iPad.

## Repository layout

```text
ios/
  Aniswift/          SwiftUI app sources and assets
  AniswiftWidgetExtension/  Last Updated and Profile Statistics Home Screen widgets
  AniswiftTests/     Swift Testing suites for decoding, titles, dates, stack links, store sync and OAuth callbacks
  Aniswift.xcodeproj Xcode project and shared scheme
  README.md           Setup, feature, settings and release guide
.github/workflows/    Build, format, test and release workflow
docs/
  ARCHITECTURE.md       Project structure, API inventory, caching and risk analysis
  PRODUCT.md            Product record: users, purpose, constraints and principles
  DESIGN.md             Interface reference: tokens, components, interaction and copy rules
  context-aniswift.md   Design operating brief
  decisions.md          Decision log
  evaluation-aniswift.md UX evaluation
```
