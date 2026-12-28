# Spotter

An iPhone and Apple Watch app for scoring archery rounds by plotting each arrow on the target.

> **Work in progress.** Version 0.1. The Xcode project still uses the old name, ArcheryScoring.

<!-- Screenshot or GIF of the scoring screen goes here -->

## What works now

- **Plot to score:** place each arrow on the target face and the app scores it with 10-ring World Archery scoring, including Xs.
- **iPhone and Watch:** score on either one, and rounds sync between them.
- **Apple Health:** each round is saved as an Archery workout, with heart rate and energy.
- **Quick start:** a widget starts an 18, 30, 50 or 70 m round, or a custom one.
- **Sight marks:** keeps your sight setting for each distance.
- **History:** averages, X count and a summary for every round.
- **Notes:** formatted notes with photos, which can link to a specific end.
- **Import and share:** reads rounds from CSV files, including RISE exports, and shares a round as an image.

## Build it

Needs Xcode with the iOS 27 SDK. The app runs on iOS 27 and watchOS 26 or later.

1. Open `ArcheryScoring.xcodeproj`.
2. Under **Signing & Capabilities**, choose your own team for all three targets.
3. Run the `ArcheryScoring` scheme on your iPhone.

## How it's organized

- `Shared`: data models, scoring rules, target face, Health workouts and sync
- `iOS`: the iPhone app
- `Watch`: the Apple Watch app
- `Widgets`: the Start Round widget

Built with SwiftUI, SwiftData, HealthKit, WatchConnectivity and WidgetKit.

## Credits

Designed by Daksh Rana and built with Claude Code.
