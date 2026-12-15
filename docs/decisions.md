# Decisions

## 2026-11-26 · Every edge carries 34% and 46% white
- Decided by: agent default while the designer has not answered
- Why: the 8–14% white measured about 1.3:1 against the canvas and the 22% that replaced it about 2.05:1 against a
  surface, both short of the 3:1 non-text floor an edge that carries a boundary has to clear
- Rejected: keeping the softer edges for a quieter page
- Rests on: the platform's non-text contrast recommendation

## 2026-11-26 · A failure is a notice at the bottom edge, not an alert
- Decided by: agent default while the designer has not answered
- Why: a dialog stopped the screen for a sentence worth reading once, and took VoiceOver focus away from where the
  reader was
- Rejected: keeping the alert for every failure, and keeping it only for a session that ended
- Rests on: error recovery without losing the screen, and the notice panel every screen already drew

## 2026-11-26 · Undo covers a progress step as well as a removal
- Decided by: agent default while the designer has not answered
- Why: a stray swipe changed a number the reader would have had to remember to correct
- Rejected: a confirmation dialog before each step, which would tax every deliberate one
- Rests on: reversal as the reader's own, and the six-second bar the list already had

## 2026-11-26 · An empty state is the system's own view
- Decided by: agent default while the designer has not answered
- Why: nine screens stated "nothing here" in two grammars, and the system's view is the shape the reader already knows
- Rejected: one hand-built block styled like the app's own cards
- Rests on: platform convention, and the step out of every dead end

## 2026-11-26 · The appearance stays dark only
- Decided by: the designer, in answer to the init interview
- Why: posters glow against the black, and a light appearance would need its own contrast pass on every token
- Rejected: following the system appearance, and shipping both appearances from one token set
- Rests on: `docs/PRODUCT.md` (constraints) and `docs/DESIGN.md` (the world and its tokens)

## 2026-11-26 · The AniList copy is stated in Settings
- Decided by: the designer's record in `docs/PRODUCT.md`, applied in the interface by an agent default
- Why: a reader editing a score could not know a second account had changed, and the mirror is permanent
- Rejected: a separate About page for it, which the reader would have to find
- Rests on: transparent consequences, and the one-way mirror in `docs/PRODUCT.md`

## 2026-11-26 · The shared models use Observation, not `ObservableObject`
- Decided by: agent default while the designer has not answered
- Why: a body now redraws for the properties it reads rather than for every change on the shared model, and the
  deployment target is iOS 17 where the macro is available
- Rejected: keeping `@Published` and `@EnvironmentObject`, which the platform now supersedes
- Rests on: the SwiftUI review, and a green build


## 2026-11-26 · A list says when it has read every entry
- Decided by: agent default while the designer has not answered
- Why: the count's plus sign carried a sentence's worth of meaning in one character, and a list that had read every
  page looked the same as one that stopped
- Rejected: leaving the plus sign alone, and replacing it with a word in the count
- Rests on: natural stopping points, and a reader who can tell a complete list from a partial one

## 2026-11-26 · The tabs answer Command-1 through Command-5
- Decided by: agent default while the designer has not answered
- Why: the tab bar was the only way across the five tabs, and a hardware keyboard had no path to it
- Rejected: visible per-tab controls in each screen's bar, which would add chrome to every page for a shortcut
- Rests on: the one list of tabs in `tabOrder`, and a shortcut that belongs to the tab bar's own action


## 2026-11-26 · A widget's +1 is given the token outside the Keychain
- Decided by: agent default while the designer has not answered
- Why: an interactive button runs in the extension's own process, and an extension cannot read the app's Keychain item
  without a keychain access group whose name is only resolved at signing, so the button could not reach MyAnimeList at all
- Rejected: an App Group UserDefaults copy in plain text, a widget that only opens the app for a tap, and dropping
  the button from the widget
- Rests on: the App Group container's protection until the device is first unlocked, and the file being removed at
  sign-out


## 2026-11-26 · The app draws in a light appearance too
- Decided by: the designer, asking for a light mode
- Why: the ledger's rules are colour-agnostic — one hairline, one corner, one accent — so the world carries in a
  white canvas with ink instead of white, and a reader in daylight is not handed a dark room
- Rejected: keeping the dark-only build and offering a "dim" variant of it
- Overturns: the 2026-11-26 decision that the appearance stays dark only. `docs/PRODUCT.md` and `docs/DESIGN.md` are updated
  in the same change, and System is the default so the device decides until the reader chooses




## 2026-11-26 · The App Group is read back from the signature
- Decided by: the designer, who does not want a certificate's group written into the app
- Why: a widget reads the app's snapshot through an App Group the signature has to grant, and which groups arrive
  depends on the certificate — a sideload certificate carries its own five, a team carries the app's — so naming one
  in the project would tie the app to that certificate and leave every other build without a container
- Rejected: writing one certificate's group into the two `.entitlements` files, which needed an edit per certificate;
  a list of known groups, which only worked for the certificates someone typed in; and a widget with no group at
  all, which cannot read anything
- Rests on: `AppGroup`, which reads its own entitlements through Security's task API
  (`SecTaskCopyValueForEntitlement`, looked up at runtime so a system without it falls back to the app's own group)
  and takes the first group that opens



## 2026-11-26 · A catalog answer is kept outside the view that asked for it
- Decided by: the agent, as a default while a studio page's first load still comes up empty
- Why: a studio page asked the right query and still showed "No titles found", and the row count its own debug line was meant to append never reached the screen, so the answer was being lost by the view that asked rather than by the provider; a page kept in the store survives a screen that is rebuilt mid-request
- Rejected: another retry inside the view, which had already failed four times; and moving the whole facet screen into the store, which is a larger change than the evidence supports
- Rests on: `Store.catalogAnswer(_:)` and `remember(_:key:)` with `PosterResults.answerKey`, which names a page by its facet, sort and search so two studios never share an answer

## 2026-11-26 · One action keeps one name
- Decided by: the agent, from the improvement list's consistency item
- Why: "Remove from My List" and "Remove from List" named one action in two places, as did "View on MyAnimeList" and "View on MAL", and a reader learns a control once
- Rejected: the longer form everywhere, since the title menu is the shorter place to read it
- Rests on: `TitleScreen`'s title menu and its editor, which now both say "Remove from List", and the title and review menus, which both say "View on MAL"

## 2026-11-26 · A card says what happened, and opens what it draws
- Decided by: the agent, from the improvement list, now carried in `.impeccable/evaluation-aniswift-current.md`
- Why: a refused **+1** was answered at the next launch, hours later, which reads as a tap that missed; a tap on a card's own margin did nothing, the one dead target on the Home Screen; and the statistics card stopped at medium while the view already knew four totals
- Rejected: taking the button off the card, which costs the surface its reason to exist; and a notification, which the app refuses
- Rests on: `AniswiftWidgetEntry.refused`, `WidgetRoute`, the refusal line in `AniswiftWidgetRowView` and `AniswiftAiringRowView`, `AniswiftStatsView.largeLayout`, and `AniswiftApp.openWidgetLink` answering `list` and `profile`
