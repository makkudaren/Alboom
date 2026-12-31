# Album Sorter (skeleton)

A tiny iPhone app with one screen and one button. It exists only to show how
the build works when you have a Windows PC and no Mac. The real sorting
features come later.

## How the workflow works

You can't build iPhone apps on Windows, so GitHub builds them for you on one
of its Macs:

```
You edit code in VS Code (Windows)
        │  push to GitHub
        ▼
GitHub Actions starts a Mac in the cloud (.github/workflows/build.yml)
        │  1. compiles the app for a real iPhone   → AlbumSorter.ipa
        │  2. compiles it again for the simulator
        │  3. opens it in an iPhone simulator      → screenshots (light + dark)
        ▼
You download the .ipa and the screenshots from the run's page
```

## Files

| File | What it is |
|---|---|
| `Sources/AlbumSorterApp.swift` | The app's code (one screen) |
| `Info.plist` | App settings: name, version, minimum iOS (16.0) |
| `.github/workflows/build.yml` | The instructions GitHub's Mac follows |
| `.gitignore` | Files that must never be uploaded (build output, photos) |

## Run it on GitHub, step by step

You need a free GitHub account (github.com → **Sign up**).

1. **Create the repository**
   1. On github.com, click **+** (top right) → **New repository**.
   2. Name: `album-sorter`. Choose **Private** if you don't want others to see it.
   3. Leave every box unticked. Click **Create repository**.
2. **Upload this folder**, using either way:
   - **Easiest:** on the new repository's page click **uploading an existing
     file**, then drag in the `Sources` folder, `Info.plist`, `README.md` and
     `.gitignore`. Click **Commit changes**. If the repository doesn't now
     show a `.github` folder (folders starting with a dot often get left
     out), click **Add file → Create new file**, type the
     name `.github/workflows/build.yml`, paste in the contents of that file
     from VS Code, and click **Commit changes**.
   - **From VS Code:** click the **Source Control** icon on the left →
     **Publish to GitHub** and follow the prompts. This uploads everything,
     hidden folders included.
3. **Watch the build**
   1. On the repository page, click the **Actions** tab.
   2. Click the newest run. A yellow dot means it is running (about 5 to 10
      minutes), a green tick means it worked, and a red cross means it failed.
   3. If it failed, click the red step to read the error.
4. **Download the results**
   1. On the finished run's page, scroll down to **Artifacts**.
   2. Click **screenshots** to download a zip with `home-light.png` and
      `home-dark.png`. That is the app running on a simulated iPhone.
   3. Click **AlbumSorter-ipa** to download the app file. It is unsigned.
      Your iPhone can't open it until it is signed, which comes later.

Tip: the **GitHub Actions** extension for VS Code (VS Code suggests it when
you open this folder) shows these runs inside VS Code.

## Making a change

1. Edit `Sources/AlbumSorterApp.swift` in VS Code, for example change the text
   `"Album Sorter"`.
2. Upload or push the change. A new run starts automatically.
3. Check the new screenshots.
