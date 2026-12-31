# Album Sorter

An iPhone app for clearing out unsorted photos. It shows you the photos that
aren't in any album, one at a time, newest first. Tap an album to file the
photo, or skip it and move on.

- Sort the whole library, or just this week, this month, this day in past
  years, or any single month or year.
- Progress bars show how much of the library and of each period is in an album.
- A daily goal counts the photos you file each day. You can set it from 10 to 200.
- You can create an album while sorting, and undo any step in the session.
- Skipped photos come back the next time you open the app.
- The app never deletes photos. Undo only takes a photo back out of an album.
- Videos aren't included yet.

Requires iOS 16. The app needs full photo access, because iOS doesn't let apps
with limited access see your albums.

## Building

There is no Xcode project. [The build workflow](.github/workflows/build.yml)
compiles `Sources/` with `swiftc` on a GitHub-hosted Mac, so you can work on the
app from Windows or Linux. It runs on every push and pull request, and you can
start it by hand from the Actions tab.

Each run produces three artifacts:

- `AlbumSorter-ipa`: the iPhone build. It is unsigned, so you have to sign it
  before it will install on a phone.
- `AlbumSorter-simulator`: the simulator build, for trying the app in a browser
  with [Appetize](https://appetize.io). Unzip the download once and upload the
  `AlbumSorter-simulator.zip` inside it.
- `screenshots`: the welcome, overview and sorting screens in light and dark
  mode, taken in the simulator.

There are no automated tests yet, so check the screenshots after changing the UI.

## Code

- `PhotoStore.swift` does all reading from and writing to the photo library.
- `PhotoGroup.swift` defines the time periods and counts the photos in each.
- `DailyGoal.swift` saves the daily goal and today's count.
- `SorterModel.swift` holds the queue, the skipped photos and the undo history.
- `HomeView.swift` is the overview, `SorterView.swift` is the sorting screen, and `PhotoView.swift` loads the photo.
- `Theme.swift` has the colours, button styles and the empty-state view.
