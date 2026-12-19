<p align="center">
  <img src="docs/assets/banner.svg" width="100%" alt="Aniswift — anime and manga, as a ledger">
</p>

<p align="center">
  <a href="https://github.com/jacobxhoang/aniswift/actions/workflows/ios.yml"><img src="https://github.com/jacobxhoang/aniswift/actions/workflows/ios.yml/badge.svg" alt="Build Aniswift IPA"></a>
  <img src="https://img.shields.io/badge/platform-iOS%2017%2B-blue" alt="Platform: iOS 17+">
  <img src="https://img.shields.io/badge/UI-SwiftUI-orange" alt="Built with SwiftUI">
  <a href="https://github.com/jacobxhoang/aniswift/releases/download/nightly/Aniswift-Nightly-Unsigned.ipa"><img src="https://img.shields.io/badge/download-nightly%20IPA-black" alt="Download the nightly IPA"></a>
</p>

<p align="center">
  <strong>A native anime and manga tracker for iPhone and iPad.</strong><br>
  Browse the catalog, track your progress on MyAnimeList, follow friends' public activity, and read reviews and
  interest stacks — in a SwiftUI app that talks straight to public APIs: no backend, no account system, no database of
  its own.
</p>

## Contents

- [Features](#features)
- [Download](#download)
- [Getting started](#getting-started)
- [Data sources](#data-sources)
- [Project structure](#project-structure)
- [Development](#development)
- [Documentation](#documentation)
- [Credits](#credits)

## Features

- **Anime and Manga lists** — status groups, a Sort and Filter sheet (order, direction, status, format, entry and year
  chips, remembered per tab), search, pagination, swipe to update progress, swipe to remove with a six-second Undo, a
  full editor for scores, repeat counts, dates, notes and custom lists, and a way to start a rewatch.
- **Discover** — seasonal and ranked shelves, per-kind search, genre and theme pages, pages for studios, producers and
  magazines, and a browsable magazines and companies catalogue.
- **Title pages** — summary, metadata, relations, characters, recommendations, trailer, theme songs, reviews, interest
  stacks and friends' list activity; a countdown to the next episode of an airing anime, in the header and on its list
  row (amber while you are behind, green once you have caught up); a full-screen poster viewer with zoom; character
  pages and voice actor / staff pages.
- **Feed** — friends' public updates, paged as you scroll, with native friend profiles (statistics, favorites, recent
  activity and their own friends), plus MyAnimeList's **News**: each article opens in the app with its text, pictures
  and video, and MyAnimeList links inside it open their own page in the app. Signed in, the list also carries the
  chapter and episode discussion topics of your own anime and manga, posted in the last week.
- **Profile** — your statistics for both kinds, friends, public favorites (anime, manga, characters and people),
  custom lists, and a share link to your MyAnimeList profile.
- **Widgets** — **Last Updated Anime** and **Last Updated Manga** on the Home Screen, with a poster, a progress bar,
  the count and a **+1** that updates MyAnimeList without opening the app; **Next Episode**, with the countdown to each
  airing anime's next episode; and **Profile Statistics**, with your totals. Next Episode and Profile Statistics also
  have Lock Screen layouts.
- **Settings** — appearance (System, Light or Dark), accent color, preferred title language, adult-content switch,
  in-app link handling, a post-completion score prompt, preferred launch screen, which list groups open first, a Face
  ID or passcode lock with its timer, iOS 26 tab-bar behavior, cache and search-history clearing, per-kind control over
  what a title page shows, profile switches, a read-only AniList sign-in with its lists, and an About page.
- **Welcome tour** — the first launch opens a short tour of the menus, one page each. Skip it at any step; play it
  again from **Settings → About**.

## Download

| Channel | What it is | Download |
| --- | --- | --- |
| Nightly | The tip of `main`, rebuilt into one rolling prerelease on every push | [Aniswift-Nightly-Unsigned.ipa](https://github.com/jacobxhoang/aniswift/releases/download/nightly/Aniswift-Nightly-Unsigned.ipa) |
| Stable | A tagged build, published on `ios-v*` | [Releases](https://github.com/jacobxhoang/aniswift/releases) |

> [!NOTE]
> Both are unsigned device builds: sign one with your own profile, or import it into a sideloading tool, before
> installing it on an iPhone or iPad.

## Getting started

### Requirements

- iPhone or iPad running iOS 17 or newer.
- [Xcode 26](https://developer.apple.com/xcode/) and the iOS 26 SDK to build from source.
- A MyAnimeList API application with the redirect URL `org.aniswift.ios://oauth` for sign-in. The build carries an iOS
  Client ID in `Info.plist` (`AniswiftMALClientID`), which CI overwrites from the `MAL_IOS_CLIENT_ID` secret when one
  is set — the app has no field for it, so a build signs in with the ID it was built with.
- No AniList application is needed for the read-only AniList section: the build ships a client ID, and you can put
  your own in `Info.plist` (`AniswiftAniListClientID`) instead.

### Build and run

1. Open `ios/Aniswift.xcodeproj` in Xcode 26.
2. Select the **Aniswift** scheme and an iPhone or iPad simulator, then press Run.
3. For a physical device, select your team under **Signing & Capabilities**, pick a bundle ID available to that team if
   needed, and run on the device.

Command-line simulator build:

```sh
xcodebuild -project ios/Aniswift.xcodeproj -scheme Aniswift \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Cover art and avatars are loaded with [Kingfisher](https://github.com/onevcat/Kingfisher), which Xcode resolves on the
first build; there are no other dependencies.

### Widgets and the App Group

> [!TIP]
> The Home Screen and Lock Screen widgets share an App Group with the app's extension. The build reads the App Groups
> its code signature carries and uses the first that opens, so a certificate's own group works without being written into
> the app; `group.org.aniswift.ios.shared` is the fallback when a signature cannot be read.

## Data sources

| Source | Used for |
| --- | --- |
| MyAnimeList | OAuth sign-in, private lists and list edits, your own statistics, and friends' public lists for the feed and their recent updates |
| Jikan v4 mirror | Profiles read as data: friends, lists, statistics (counted from the lists when the statistics route does not hold the profile) and favorites, before any page is asked |
| MyAnimeList pages | The statistics and favorites fallback behind the mirror, loaded by a web view's engine from the profile and favorites pages |
| Tenrai | Preferred catalog source for search, rankings, details, reviews and stacks |
| Jikan Edge | Catalog fallback, a friend's list rows for the feed's dates, and the friends list behind the mirror |
| AniList | Settings → AniList: sign-in and a read-only view of the account's lists |
| Device storage | Keychain tokens, list and feed snapshots, cached images and responses, preferences |

## Project structure

```text
ios/
  Aniswift/                    SwiftUI app sources and assets
  AniswiftWidgetExtension/     Last Updated, Next Episode and Profile Statistics widgets
  AniswiftTests/               Swift Testing suites: decoding, titles, dates, stack links, news, store sync, OAuth
  AniswiftUITests/             UI test that walks a list into a title
  Aniswift.xcodeproj/          Xcode project and shared scheme
  README.md                    Setup, feature, settings and release guide
.github/workflows/ios.yml      Format check, unit tests, unsigned/signed IPA build, tagged releases and nightly
docs/
  ARCHITECTURE.md              Project structure, API inventory, caching and risk analysis
  PRODUCT.md                   Product record: users, purpose, constraints and principles
  DESIGN.md                    Interface reference: tokens, components, interaction and copy rules
  context-aniswift.md          Design operating brief
  decisions.md                 Decision log
  evaluation-aniswift.md       UX evaluation
```

## Development

- **Format** — `swift-format` from the Xcode 26 toolchain against the repository's `.swift-format` (120 columns, 4
  spaces). CI lints only the Swift files a change touches:

  ```sh
  xcrun swift-format lint --strict --configuration .swift-format <file.swift>
  ```

  Run `xcrun swift-format format --in-place <file.swift>` to fix one.

- **Tests** — the unit suites run in CI on a simulator with the **Aniswift** scheme. The UI test in
  `AniswiftUITests/` opens a list tab and walks into a title.

- **Releases** — pushes to `main` rebuild the nightly prerelease; a tag matching `ios-v*` publishes a release. The
  workflow lives in [`.github/workflows/ios.yml`](.github/workflows/ios.yml), and the signed-build secrets are
  described in the [iOS guide](ios/README.md).

## Documentation

| Document | What it covers |
| --- | --- |
| [iOS guide](ios/README.md) | Setup, feature walkthrough, settings, data sources and release guide |
| [Product record](docs/PRODUCT.md) | Users, purpose, positioning, constraints and principles |
| [Architecture](docs/ARCHITECTURE.md) | Structure, API inventory, caching and risk analysis |
| [Interface reference](docs/DESIGN.md) | Tokens, components, interaction and copy rules |
| [Decision log](docs/decisions.md) | Each choice, its reason and what it rejected |
| [UX evaluation](docs/evaluation-aniswift.md) | What holds, what fails and what is missing |
| [Releases](https://github.com/jacobxhoang/aniswift/releases) | Nightly and tagged builds |

## Credits

- [Kingfisher](https://github.com/onevcat/Kingfisher) for image loading and caching.
- [MyAnimeList](https://myanimelist.net), [Jikan](https://jikan.moe), Jikan Edge,
  [Tenrai](https://api.tenrai.org/v1) and [AniList](https://anilist.co) for the data the app reads.
