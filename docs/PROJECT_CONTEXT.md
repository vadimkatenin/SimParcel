# Project context

## Confirmed decisions

- SimParcel delivers files and links to ordinary iOS simulators and to booted Xcode Canvas devices.
- Canvas uses CoreSimulator's separate `previews` device set. It is optional on installations that do not support it.
- Standard and Canvas broadcasts stay separate. Canvas selection IDs are namespaced; `simctl` receives the raw device UDID and the matching `--set` argument.
- Xcode boots and opens Canvas devices. SimParcel can shut down booted iOS devices in either known device set when the user requests it. An unavailable Canvas selection stays selected and cannot receive files; refresh must not redirect it to another simulator.
- Contributor commits are preserved when integrating external pull requests.

## Implementation

- The selected Xcode determines whether SimParcel opens Simulator.app or DeviceHub.app. Device Hub uses its registered `devices://` URL scheme.
- Automatic device refresh preserves operation errors and successful Show retries clear the previous error. Refresh failures remain visible.
- Simulator services, command execution, and selection persistence have protocol boundaries for constructor injection in tests.
- The simulator panel uses a persistent AppKit status item in the macOS menu bar and is also available in the main window. Its recent section fills up to five visible places with stopped standard devices ordered by CoreSimulator's most recent use timestamp. The panel refreshes while open without disabling its controls during passive polls. Quit All takes a fresh inventory, sends a shutdown to each iOS UDID in its own device set, and reads the state again.
- Paste in a simulator row delivers the captured clipboard to that running device through the existing delivery service, and its result replaces the row's runtime line so the panel keeps its height. The panel offers paste only for images, links (including copied web addresses), and files; plain text isn't pasted there because Simulator already syncs the Mac clipboard. Paste in the main window (⌘V through Edit ▸ Paste, or the drop zone's paste button, which appears only when the clipboard holds an image, link, or files) adds the same kinds of content to the queue; plain text isn't pasted anywhere. Copied images become PNG.
- The menu bar panel is rebuilt each time its popover opens, so its polling stops as soon as it closes. The popover is sized before it is shown and its devices are one list under steady Running and Recent headers, so starting or stopping a device slides its row without moving or resizing the panel. The popover window becomes key on open without activating the app, so hover and keyboard work at once and the main window stays where it is. Its clipboard card describes the pasteboard from types and `detectedPatterns` only, without reading clipboard data.
- While the menu bar item is visible, SimParcel watches each device set's `device.plist` files with FSEvents (CoreSimulator rewrites them on every state change) and re-reads the inventory, so the menu bar icon shows the running count without polling. It watches the nearest existing parent of each device set, so a Canvas set Xcode creates later is still seen, and a change reported during a read triggers one more read. The count uses monospaced digits; on a crowded menu bar macOS may still hide the item.
- Clicking a standard device row starts it or, if running, brings it forward and closes the panel once that succeeds. Device Hub selects the device; Simulator.app can't switch the device of a window that is already open, so with older Xcode the item is labeled Show Simulator and only brings Simulator forward (not verified here: this Mac has only Xcode 27). Each row's ⋯ menu offers Bring to Front (Show in Device Hub or Show Simulator), Copy Screenshot (PNG and TIFF), Toggle Light/Dark Appearance, Copy UDID, and Erase Content and Settings. Canvas rows offer only the screenshot and UDID. Erase asks for confirmation, shuts a running device down, runs `simctl erase`, and starts it again. Results replace the row's runtime line like paste results and always stay on the row that started the action. After a row action writes to the clipboard, the panel re-reads the clipboard preview. Before macOS 15.4, which has no paste prompt, the preview reads copied text to detect links.
- Settings, Welcome, and What's New are pages inside the main window that cover the queue; there is no separate Settings scene, and ⌘, opens the main window on Settings. Settings controls the menu bar item and macOS login registration. Closing the main window keeps SimParcel running. Quit in the menu bar panel exits the app.
- Welcome appears for new users until they finish it, even if a saved simulator selection later makes them look like upgrading users, and offers the menu bar and login preferences. Users of releases before the introduction pages (detected by a saved simulator selection) see What's New with the same preferences once. Later releases change `AppModel.whatsNewID` and the feature list; What's New then shows again without the preferences step.
- Sources follow `Main/`, `Features/<Feature>/{View,ViewModel,Model}`, `Services/`, and `Library/`. The menu bar glyph is the template vector `MenuBarIcon` in the asset catalog.
- New simulator and Canvas UI text lives in `SimParcel/Main/Localizable.xcstrings`. Existing unrelated UI still contains legacy English literals; migrating the rest of the app is separate work.

## Verification

- The macOS `SimParcel` scheme is the build and test entry point. Use native arm64 and an isolated derived-data directory for local verification.
- Canvas and standard JSON test fixtures were reduced from `simctl list devices available --json` snapshots on Xcode 27. Their UDIDs identify test fixtures only; tests do not connect to those devices.
- Unit tests cover device-set routing, Canvas shutdown checks, optional preview-set failure, broadcast isolation, selection persistence, Show retries, and operation-status preservation.
- On 2026-12-02, all 75 tests passed using Xcode 27.2 on arm64 macOS.
- The menu bar panel, Quit All, Welcome, What's New, and Settings pages were checked in a built copy with a separate bundle identifier; a booted iPhone Air moved between Recent and Running while the panel was open. The running count, row click, and every ⋯ action including Erase were checked on a throwaway simulator that was deleted afterwards.
- Manual verification used a live iPhone Duo Canvas on iOS 27.1. Sending a text file and PNG through the built app succeeded; the file contents and Photos database record were independently checked.
- Closing the test Xcode shut down its Canvas device. Sending against the stale selection failed visibly without rebooting it. Refresh preserved the unavailable Canvas selection, retained the queue, and disabled sending.
- Show in Device Hub selected the existing iPhone 17 running iOS 27.0. The legacy Simulator launch path is covered by a command-runner test; a legacy Xcode GUI was not launched.
- The `previews` set was checked with Apple's installed `simctl`; the `devices` scheme was checked in DeviceHub.app's bundle metadata and exercised through the app.
- App installation, push delivery, and media variants use command-routing tests for Canvas. Real Canvas verification covered PNG and ordinary file delivery.
