<p align="center">
  <img src="docs/assets/banner.svg" width="100%" alt="Aniswift — anime and manga, as a ledger">
</p>

<p align="center">
  <a href="https://github.com/jacobxhoang/aniswift/actions/workflows/ios.yml"><img src="https://github.com/jacobxhoang/aniswift/actions/workflows/ios.yml/badge.svg" alt="Build Aniswift IPA"></a>
  <img src="https://img.shields.io/badge/platform-iOS%2017%2B-blue" alt="Platform: iOS 17+">
  <img src="https://img.shields.io/badge/UI-SwiftUI-orange" alt="Built with SwiftUI">
  <a href="https://github.com/jacobxhoang/aniswift/releases/download/nightly/Aniswift-Nightly-Unsigned.ipa"><img src="https://img.shields.io/badge/download-nightly%20IPA-black" alt="Download the nightly IPA"></a>
</p>

A native anime and manga tracker for iPhone and iPad. Browse the catalog, track your progress on MyAnimeList, follow
friends' public activity, and read reviews and interest stacks — in a SwiftUI app that talks straight to public APIs: no
backend, no account system, no database of its own.

## Features

- **Anime and Manga lists** — status groups, sort and filter, search, swipe to update progress or remove with Undo,
  and a full editor for scores, dates, notes and custom lists.
- **Discover** — seasonal and ranked shelves, genre and theme pages, studio, producer and magazine pages.
- **Title pages** — details, characters, reviews, trailer, interest stacks, next-episode countdown and a full-screen
  poster viewer.
- **Feed** — friends' public updates with friend profiles, MyAnimeList's news, and the discussion topics of your own
  anime and manga.
- **Profile** — statistics, friends, favorites, custom lists and a share link to your MyAnimeList profile.
- **Widgets** — Last Updated Anime and Manga with a **+1** button, Next Episode, and Profile Statistics, on the Home
  Screen and the Lock Screen.
- **Settings** — appearance, accent color, title language, lock, tab bar behavior, AniList lists and more.

## Download

| Channel | What it is | Download |
| --- | --- | --- |
| Nightly | The tip of `main`, rebuilt into one rolling prerelease on every push | [Aniswift-Nightly-Unsigned.ipa](https://github.com/jacobxhoang/aniswift/releases/download/nightly/Aniswift-Nightly-Unsigned.ipa) |
| Stable | A tagged build, published on `ios-v*` | [Releases](https://github.com/jacobxhoang/aniswift/releases) |

Both are unsigned device builds: sign one with your own profile, or import it into a sideloading tool, before installing
it on an iPhone or iPad.

## Getting started

**Requirements:** iOS 17 or newer; Xcode 26 with the iOS 26 SDK; and a MyAnimeList API application with the redirect
URL `org.aniswift.ios://oauth` for sign-in. The build carries a MyAnimeList Client ID in `Info.plist`
(`AniswiftMALClientID`), which CI overwrites from the `MAL_IOS_CLIENT_ID` secret when one is set — the app has no
field for it. No AniList application is needed: the read-only AniList section ships with its own client ID, and
`AniswiftAniListClientID` in `Info.plist` replaces it. The widgets share an App Group with the extension: the build
reads the groups its signature carries and falls back to `group.org.aniswift.ios.shared`.

1. Open `ios/Aniswift.xcodeproj` in Xcode 26.
2. Select the **Aniswift** scheme and an iPhone or iPad simulator, then press Run. For a physical device, pick your
   team under **Signing & Capabilities** first.
3. Cover art and avatars load through [Kingfisher](https://github.com/onevcat/Kingfisher), and trailers and embedded
   videos play through [YouTubePlayerKit](https://github.com/SvenTiigi/YouTubePlayerKit); Xcode resolves both on the
   first build.

Command-line simulator build:

```sh
xcodebuild -project ios/Aniswift.xcodeproj -scheme Aniswift \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Data sources

| Source | Used for |
| --- | --- |
| MyAnimeList | Sign-in, lists and list edits, your statistics, friends' public lists and updates |
| Jikan v4 mirror | Profiles read as data: friends, lists, statistics and favorites |
| MyAnimeList pages | The statistics and favorites fallback behind the mirror |
| Tenrai | Preferred catalog source for search, rankings, details, reviews and stacks |
| Jikan Edge | Catalog fallback, a friend's list dates and the friends list behind the mirror |
| AniList | Settings → AniList: sign-in and a read-only view of the account's lists |
| Device storage | Keychain tokens, snapshots, cached images and responses, preferences |

## Project structure

```text
ios/Aniswift/                SwiftUI app sources and assets
ios/AniswiftWidgetExtension/ Home Screen and Lock Screen widgets
ios/AniswiftTests/           Unit tests
ios/AniswiftUITests/         UI tests
ios/Aniswift.xcodeproj/      Xcode project and shared scheme
docs/                        Architecture, design, product and decision docs
.github/workflows/ios.yml    CI: format, test, build, release and nightly
```

## Development

- `swift-format` from the Xcode 26 toolchain, configured by `.swift-format` (120 columns, 4 spaces): run
  `xcrun swift-format lint --strict --configuration .swift-format <file.swift>` (CI lints the files a change touches),
  or `xcrun swift-format format --in-place <file.swift>` to fix one.
- Unit tests run in CI on a simulator with the **Aniswift** scheme; the UI test opens a list tab and walks into a title.
- Pushes to `main` rebuild the nightly prerelease; a tag matching `ios-v*` publishes a release, and the signed-build
  secrets are described in the [iOS guide](ios/README.md).

## Documentation

- [iOS setup, features and release guide](ios/README.md)
- [Product record](docs/PRODUCT.md)
- [Architecture and API analysis](docs/ARCHITECTURE.md)
- [Interface reference](docs/DESIGN.md)
- [UX evaluation](docs/evaluation-aniswift.md)
- [Decision log](docs/decisions.md)
- [iOS releases](https://github.com/jacobxhoang/aniswift/releases)

## Credits

- [Kingfisher](https://github.com/onevcat/Kingfisher) for image loading and caching.
- [YouTubePlayerKit](https://github.com/SvenTiigi/YouTubePlayerKit) for trailers and embedded YouTube videos.
- [MyAnimeList](https://myanimelist.net), [Jikan](https://jikan.moe), Jikan Edge, [Tenrai](https://api.tenrai.org/v1)
  and [AniList](https://anilist.co) for the data the app reads.
