<img src="Resources/AppIcon.svg" alt="" width="100" align="right">

# The Explorer

A native file manager for macOS with an editable address bar, tabs and a folder tree. Keep an eye on free space across connected drives while you browse, or sort a folder by the space each item occupies on disk.

Built in Swift with AppKit and SwiftUI. The dark interface supports English and Turkish.

[![This PC showing available space on an internal APFS drive and an external exFAT SSD](docs/screenshots/drives.png)](docs/screenshots/drives.png)

| Details sorted by size on disk | Icon view with multiple tabs |
| --- | --- |
| [![The Projects folder sorted from largest to smallest](docs/screenshots/details.png)](docs/screenshots/details.png) | [![The Fieldwork folder in icon view with a PDF selected](docs/screenshots/icons.png)](docs/screenshots/icons.png) |

*Screenshots use sample drives and files. Select an image to view it at full size.*

## Build and run

Use a Mac with Xcode and a Swift 6 toolchain. The deployment target is macOS 14. Tested on Apple silicon with macOS 26.5.1, Swift 6.4.4 and the macOS 26.2 SDK.

```sh
git clone https://github.com/amITranquil/the-explorer.git
cd the-explorer
./build.sh version
./build.sh test
./build.sh release
open "The Explorer.app"
```

The build uses the Swift toolchain in `.build/swift-6.4.4.xctoolchain` if present, then the selected Xcode toolchain. It uses the macOS SDK in the selected Xcode installation. There are no package dependencies. The app is signed locally with an ad hoc signature. Public distribution requires separate signing and notarization.

## Get around

- **This PC** shows mounted, visible volumes. The sidebar keeps disk usage in view while you browse. Click a drive to open it. The eject button on an external drive asks for confirmation and uses the standard macOS eject request.
- **Address bar** accepts paths including `~/` and paths to files. Click a path component to jump to its folder.
- **Search** filters the current folder by name as you type. Press Return to include subfolders. The separate Location column shows where each match lives. The search on This PC filters drives and shortcuts.
- **Quick access** accepts pinned folders from the context menu. Expand a branch in the folder tree to list its subfolders.
- **Details** supports column sorting, multi-selection and dragging files into a folder. Dragging within the same table moves files. Hold Option to copy. Drops from other apps and drops onto the sidebar or icon view copy files.

| Action | Shortcut |
| --- | --- |
| New tab, close tab, next tab | ⌘T, ⌘W, ⌃Tab |
| Back, forward, parent folder | ⌘[, ⌘], ⌘↑ |
| Edit address, search | ⌘L, ⌘F |
| Refresh | ⌘R or F5 |
| Details, icons | ⌘1, ⌘2 |
| Show or hide hidden files | ⇧⌘. |
| Open, Quick Look, get info | Return, Space, ⌘I |
| New folder, rename | ⇧⌘N, F2 |
| Cut, copy, paste | ⌘X, ⌘C, ⌘V |
| Copy paths, move pasted files | ⌥⌘C, ⌥⌘V |
| Move to Trash after confirmation | ⌘⌫ or Forward Delete |

## Size and permission behavior

Drive capacity refreshes every five seconds and on mount changes. The bars use macOS volume capacity and available capacity. Tools that include purgeable space in their estimate may show a different number.

**Size on disk** is the default. It sums the blocks macOS reports as allocated to regular files, including hidden files and package contents. A folder scan counts hard links to the same file once within that folder. It skips symbolic links and nested mounts. APFS clones can share blocks, so this estimate may exceed the space that deleting a folder would free. Separate rows are measured independently.

**Logical size** counts the full length of each file path, including unallocated regions of sparse files. Switch the size column in the **…** menu. The table, icon view, sorting and selection total use the chosen metric. Hover over a size or press ⌘I to compare both values.

Opening a folder starts a low-priority scan of its child folders. Automatic work is limited per child to about 800 ms and 60,000 entries on internal drives or 5,000 on external and network drives. The time limit is checked between filesystem calls. Use the **…** menu to switch automatic scanning off.

- **≥** is a lower bound. An incomplete or inaccessible folder without a known size is never labeled empty. Click the warning to see paths and errors.
- **Calculate Selected Folder Sizes** in the context menu scans only selected folders. **Folder sizes** in the toolbar requests a full scan of the current directory and sorts by size, largest first. Use Cancel to stop.
- If macOS denies access, review System Settings → Privacy & Security → Files and Folders, then refresh.
- Name collisions during a copy produce a numbered copy. Move conflicts produce an error. Trash operations require confirmation. There is no permanent-delete fallback.

## Tests

`./build.sh test` creates fixtures inside `.build` for file operations, access errors, sorting, recursive search, sizing, tab switching and navigation. It exercises cancellation of a Trash request and drive eligibility without trashing files or ejecting hardware.

## License

The source code, scripts and documentation are available under the [MIT License](LICENSE).
The swan artwork in `Resources/AppIcon.svg` and `Resources/AppIcon.icns` is excluded from that license. Use your own artwork when distributing a fork.
