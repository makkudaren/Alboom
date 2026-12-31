# Album Sorter

An iPhone app for sorting a backlog of photos into albums. It shows you the
photos that aren't in any album yet, one at a time.

- Swipe left to skip and right to go back.
- Tap an album to file the photo, or create a new one.
- Swipe up, or tap Delete, to move the photo to an album called "Delete".
- Pull down to make it a favorite.
- Undo reverses filing, deleting and favorites.

You can sort everything, or only this week, this month, this day in past years,
or any single month or year. The batch and your albums can both be shown as
grids. Progress bars and a daily goal show how far you've got.

**The app never deletes photos.** The Delete album is an ordinary album, and the
red number on the trash icon is how many photos are in it. To delete them, open
that album in the Photos app and delete them there. Choose Delete, not Remove
from Album.

Requires iOS 16 and full photo access, because iOS doesn't let apps with limited
access see your albums. Videos aren't part of sorting yet.

## Building

There is no Xcode project. [The build workflow](.github/workflows/build.yml)
compiles `Sources/` with `swiftc` on a GitHub-hosted Mac, so you can work on the
app from Windows or Linux. It runs on every push and pull request, and you can
start it by hand from the Actions tab.

Each run produces three artifacts:

- `AlbumSorter-ipa`: the iPhone build. It is unsigned, so you have to sign it
  before it will install on a phone.
- `AlbumSorter-simulator.zip`: the simulator build, for trying the app in a
  browser with [Appetize](https://appetize.io). Upload it as it is, without
  unzipping.
- `screenshots`: the welcome screen and each tab, taken in the simulator.

There are no automated tests yet, so check the screenshots after changing the UI.

## Code

- `PhotoStore.swift` does all reading from and writing to the photo library.
- `SorterModel.swift` holds the batch, your place in it and the undo history.
- `PhotoGroup.swift` defines the time periods and counts the photos in each.
- `DailyGoal.swift` saves the daily goal and today's count.
- `OrganizeView.swift` is the main screen, and `SwipePager.swift` handles its
  gestures.
- `DeleteAlbumView.swift`, `BrowseViews.swift` and `OverviewView.swift` are the
  other screens.
- `Grids.swift`, `PhotoView.swift` and `Theme.swift` are shared pieces.
