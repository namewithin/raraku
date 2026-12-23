# Contributing

## Setup

macOS 14 or newer and a Swift 6 toolchain. No other dependencies.

    swift build
    swift test
    ./checks/run.sh

`checks/run.sh` is the one command that must pass before a change is merged. It builds, runs the unit tests,
compares the Swift code with the oracle on a fixture, and renders the menu. `./checks/run.sh --real` also runs
checks against your own logs (slow, and the numbers depend on your machine).

## The oracle rule

`reference/analyze.py` is a second, independent implementation of the analysis in plain Python. It is the
oracle. Any change to how requests are counted or priced must change `reference/analyze.py` and the Swift code
in `Sources/RarakuCore` together, with a fixture case that shows the new behaviour. The two must stay exactly
equal: `checks/run.sh` fails when they differ.

## Prices

Edit `Resources/prices.json` (list prices only, with a source and the fetch date in `_sources` and `_as_of`),
then run `scripts/gen_prices.sh` to regenerate `Sources/RarakuCore/BuiltinPrices.swift`. A unit test fails if
they differ.

## Style

Keep it small and plain. No new dependencies, and no network code. Public API of `RarakuCore` has `///` doc
comments. Constants get a comment that says why the value is what it is. Scripts must work with the Python 3
that ships with macOS.

## Menu and icon

The menu view is one SwiftUI view used by both the menu bar and the PNG render; `checks/shared_view.py`
guards that. `scripts/make_icon.swift` draws the app icon into `Resources/AppIcon.icns`.
