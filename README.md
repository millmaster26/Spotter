<p align="center"><img src="docs/icon.png" width="128" alt="Spotter app icon"></p>

<h1 align="center">Spotter</h1>

<p align="center">An iPhone and Apple Watch app for scoring archery rounds by plotting each arrow on the target.</p>

<p align="center"><b>Work in progress · Download coming soon</b></p>

<table align="center">
  <tr>
    <th align="center" width="25%">Start a round</th>
    <th align="center" width="25%">Plot your arrows</th>
    <th align="center" width="25%">Open the score card</th>
    <th align="center" width="25%">See your round</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshot-start.png" alt="Spotter's Scoring tab, with 18, 50 and 70 m rounds ready to start"></td>
    <td align="center"><img src="docs/screenshot-scoring.png" alt="End 5 of an 18 m round, with arrows plotted on the target and scored X, 9 and 8"></td>
    <td align="center"><img src="docs/screenshot-scorecard.png" alt="The score card, with every end's arrows, score and running total"></td>
    <td align="center"><img src="docs/screenshot-summary.png" alt="Round summary: 277 out of 300, with averages and the full plot"></td>
  </tr>
</table>

<table align="center">
  <tr>
    <th align="center" width="50%">Start on Apple Watch</th>
    <th align="center" width="50%">Score from your wrist</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshot-watch-start.png" width="240" alt="Spotter on Apple Watch, with 18, 50 and 70 m rounds"></td>
    <td align="center"><img src="docs/screenshot-watch-scoring.png" width="240" alt="End 1 on Apple Watch, with three arrows plotted and scored X, 9 and 9"></td>
  </tr>
</table>

<p align="center"><sub>Simulator screenshots with a made-up round.</sub></p>

## Features

### Scoring

- 🎯 **Plot to score**: place each arrow on the target face, and Spotter scores it with 10-ring World Archery scoring, including Xs
- ⏱️ **Quick start**: a widget starts an 18, 30, 50 or 70 m round, or a custom one
- 🔭 **Sight marks**: keeps your sight setting for each distance

### iPhone and Apple Watch

- ⌚ **Score on either one**: rounds sync between them
- ❤️ **Apple Health**: saves each round as an Archery workout, with heart rate and energy

### History and Notes

- 📊 **Every round**: averages, X count and a summary
- 📝 **Notes**: formatted notes with photos, which can link to a specific end
- 📤 **Import and share**: reads rounds from CSV files, including RISE exports, and shares a round as an image

## Requirements

- iPhone with iOS 27 or later
- Apple Watch with watchOS 26 or later, if you want to score on your wrist

## Installation

### Download

Coming soon.

### Build from Source

Needs Xcode with the iOS 27 SDK.

1. Open `ArcheryScoring.xcodeproj`. The project still uses the app's old name.
2. Under **Signing & Capabilities**, choose your own team for all three targets.
3. Run the `ArcheryScoring` scheme on your iPhone.

## How It's Organized

- `Shared`: data models, scoring rules, target face, Health workouts and sync
- `iOS`: the iPhone app
- `Watch`: the Apple Watch app
- `Widgets`: the Start Round widget

Built with SwiftUI, SwiftData, HealthKit, WatchConnectivity and WidgetKit.

## Credits

Designed by Daksh Rana and built with Claude Code.
