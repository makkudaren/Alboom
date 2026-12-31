# Album Sorter

An iPhone app for sorting a backlog of photos and videos into albums. The home
screen shows your progress and lets you pick what to sort. The app then shows you
what isn't in any album yet, one at a time.

- Swipe left to skip and right to go back.
- Tap an album to file the current item, or create a new one.
- Swipe up, or tap Delete, to move it to an album called "Delete".
- Pull down to make it a favorite.
- Tap a video to play or pause it.
- Undo reverses filing, deleting and favorites.
- Turn on "Include sorted" to go through items that are already in albums too.
  Tap another album to add an item to it, or a checked album to take it out.

You can sort everything, or only this week, this month, this day in past years,
or any single month or year. The batch and your albums can both be shown as
grids. The batch grid dims and labels what's already in an album. Progress bars
and a daily goal show how far you've got.

**The app never deletes or edits photos or videos.** It only changes albums and
favorites. The Delete album is an ordinary album, and the red number on the trash
icon is how many items are in it. To delete them, open that album in the Photos
app and delete them there. Choose Delete, not Remove from Album.

Requires iOS 16 and full photo access, because iOS doesn't let apps with limited
access see your albums.

## Building

There is no Xcode project. [The build workflow](.github/workflows/build.yml)
compiles `Sources/` with `swiftc` on a GitHub-hosted Mac, so you can work on the
app from Windows or Linux. It runs on every push and pull request that changes
the app, and you can start it by hand from the Actions tab.

To try out changes without waiting for a build, use the browser copy in
[mockup/](mockup/README.md).

Each run produces three artifacts:

- `AlbumSorter-ipa`: the iPhone build. It is unsigned, so you have to sign it
  before it will install on a phone.
- `AlbumSorter-simulator.zip`: the simulator build, for trying the app in a
  browser with [Appetize](https://appetize.io). Upload it as it is, without
  unzipping.
- `screenshots`: the welcome screen and each tab, taken in the simulator.

Two checks protect the photo library, and the build fails if either does:

- No code that can delete, edit or import photos and videos is allowed in
  `Sources/`.
- `SelfTest.swift` files, deletes, puts back and undoes real items in the
  simulator, then checks that every original file is byte for byte the same.

Nothing tests the UI, so check the screenshots after changing it.

## Code

- `PhotoStore.swift` does all reading from and writing to the photo library.
- `SorterModel.swift` holds the batch, your place in it and the undo history.
- `PhotoGroup.swift` defines the time periods and counts the photos in each.
- `DailyGoal.swift` saves the daily goal and today's count.
- `OrganizeView.swift` is the main screen, and `SwipePager.swift` handles its
  gestures.
- `BatchView.swift`, `DeleteAlbumView.swift`, `BrowseViews.swift` and `OverviewView.swift` are the
  other screens.
- `Grids.swift`, `PhotoView.swift` and `Theme.swift` are shared pieces, and
  `VideoView.swift` plays videos.
