# Album Sorter

An iPhone app for sorting a backlog of photos and videos into albums. The
home screen shows your progress, with a card for every month and year, and lets you
pick what to sort. The Organize tab then shows you what isn't in any album yet, one
at a time.

- Swipe left to skip and right to bring the last one back.
- Tap an album to file the current item, or create a new one.
- Swipe up to move it to an album called "[DELETE]". The app creates that album
  if you don't have it yet. Swipe up again on something in "[DELETE]" to take it out.
- Pull down to make it a favorite.
- Tap a video to play or pause it. Hold a Live Photo to play it. Both play with
  sound, even when the iPhone is set to silent. Once a video has started, drag along
  the bar at the bottom to go forward or back.
- Pinch or double-tap to zoom in, and drag to move around. Double-tap again to
  zoom out.
- Undo reverses filing, deleting and favorites.
- Tap the info button for the date, file size, resolution, camera settings and
  location, and to share it.
- Small previews above the photo show what comes next. Tap one to go to it.
- Turn on "Include sorted" to go through items that are already in albums too.
  Tap another album to add an item to it, or a checked album to take it out.

You can sort everything, or only this week, this month, this day in past years,
or any single month or year. The batch and your albums can both be shown as
grids. Small previews have a tiny folder in the corner if the item is in an album, and progress
bars show how far you've got. The Photos tab and each album can be split by month
and day, or shown as one plain grid. Drag the handle that appears at the side to
scroll through time. Pull an open photo up or down, or
pinch it small, to go back to the grid. Tap it to hide everything around it.

The buttons at the top of an open photo make it a favorite, show its details, show
and change which albums it's in, and move it to "[DELETE]" or back. What's in that
album looks almost black with a faded trash icon everywhere except in the album
itself. When you open it, only its top right corner looks like that. To hide it
from the Photos tab and your albums, turn off "Show deleted items" in the menu with
the three dots.

To go on in the Organize tab from an open photo, tap its info button and then "Organize
from here". If it's in an album already, you start with the next one that isn't.

Share, in the same place, opens the share sheet of iOS. It sends a full-quality copy
with any edits, including details such as the location. A Live Photo is sent as a still
photo.

To change many items at once, open the menu with the three dots in the Photos tab or
an album and choose Select. Tap items or drag sideways across them (dragging up or down
scrolls as usual), or use "Select all". Then add them to an album, take them out of this one, share them, or
move them to "[DELETE]". That album shows what you put in it last first.

To combine albums, open the menu with the three dots in the Albums tab, choose Select
and tap two or more. Everything goes into one of them or into a new album, and the
others stay, empty. Photos only leave an album once the app has checked that they're
in the combined one. Undo stays below your albums until you close it. To remove an
empty album, delete it in the Photos app.

To change the order of your albums, tap Reorder on the Organize screen, then hold
an album and drag it. The Albums tab shows them in the same order. This doesn't change their order in
the Photos app. An album's page has a menu for renaming it and for opening Photos.

Apple has no link to one album, so that menu says which album to look for. Opening
Photos never changes anything.

**The app never deletes or edits photos or videos.** It only changes albums and
favorites. "[DELETE]" is an ordinary album, and the red number on the trash
icon is how many items are in it. To delete them, open that album in the Photos
app and delete them there. Choose Delete, not Remove from Album.

That album used to be called "Delete" or "[ TO DELETE ]". The app renames it once. If
you already have a "[DELETE]" album, it moves the items there instead and leaves the
old album empty.

Requires iOS 16 and full photo access, because iOS doesn't let apps with limited
access see your albums.

## Building

There is no Xcode project. [The build workflow](.github/workflows/build.yml)
compiles `Sources/` with `swiftc` on a GitHub-hosted Mac, so you can work on the
app from Windows or Linux. It runs on every push and pull request that changes
the app, and you can start it by hand from the Actions tab.

To try out changes without waiting for a build, use the browser copy in
[mockup/](mockup/README.md).

Each run produces two artifacts:

- `AlbumSorter-ipa`: the iPhone build. It is unsigned, so you have to sign it
  before it will install on a phone.
- `AlbumSorter-simulator.zip`: the simulator build, for trying the app in a
  browser with [Appetize](https://appetize.io). Upload it as it is, without
  unzipping.

Two checks protect the photo library:

- The build fails if `Sources/` has code that can delete, edit or import photos
  and videos.
- [The safety check](.github/workflows/safety.yml) files, renames, puts back and
  undoes with real items in a simulator, then checks that every original file is
  byte for byte the same. It takes several minutes, so it runs beside the build
  and only when the code that changes the library does. The build doesn't wait for
  it, so look at its result before you install a new version.

Nothing tests the UI, so try it in Appetize after changing it.

## Icon

`Icon/icon.svg` is the original. The PNG files next to it are what the iPhone uses,
at 120 and 180 pixels, so export both again after changing it.

## Code

- `PhotoStore.swift` does all reading from and writing to the photo library.
- `PhotoShare.swift` makes a copy to share and opens the share sheet.
- `PhotosApp.swift` opens Apple's Photos app.
- `SorterModel.swift` holds the batch, your place in it and the undo history.
- `PhotoGroup.swift` defines the time periods and counts the photos in each.
- `OrganizeView.swift` is the main screen. `SwipePager.swift` draws its cards and
  handles the gestures, and `Filmstrip.swift` shows the small previews.
- `PhotoZoom.swift` handles pinching, double-tapping and moving a zoomed photo.
- `CombineAlbums.swift` asks where to combine albums, and offers to undo it.
- `Selection.swift` has what's selected in a timeline, and the buttons for it.
- `PhotoActions.swift` has the buttons on an open photo, and `PhotoMark.swift` draws
  what previews show about an item.
- `InfoView.swift` shows the details that `PhotoDetails.swift` reads.
- `TimelineGrid.swift` is the grid in the Photos tab and in albums, with its scroll
  handle. `PhotoDay.swift` splits the photos into days for it.
- `BatchView.swift`, `DeleteAlbumView.swift`, `BrowseViews.swift` and
  `OverviewView.swift` are the other screens.
- `AlbumGrid.swift` shows the albums and lets you drag them into order.
- `VideoView.swift` plays videos and `LivePhotoView.swift` plays Live Photos.
- `Grids.swift`, `PhotoView.swift` and `Theme.swift` are shared pieces.
