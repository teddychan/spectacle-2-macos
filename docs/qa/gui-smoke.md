# Spectacle 2 GUI smoke test

About 10 minutes, on the release build a user installs. Run it before a release ships.

`swift test` already covers everything that doesn't need a screen: the frame of every window
action, half and corner cycling, thirds, gaps, undo and redo, Next and Previous Display; the
settings defaults and persistence; the shortcut recorder (Esc, Delete, modifiers, pausing hot keys
while recording); the menu's items, order, shortcuts and disabled states; Info.plist, the appcast,
CHANGELOG, What's New and every translation. This list covers only what needs a real screen,
real windows and the macOS permission system.

## Before you start

- Install the build under test (the release zip or `brew upgrade --cask spectacle-2`).
- The steps use the default shortcuts. If you changed any (an upgrade keeps them), run the list
  in a test user account, or note your bindings and put them back afterwards.
- Quit any other window manager (Magnet, Rectangle) so it can't answer the shortcuts.
- Open a plain window to move: a TextEdit document works. Keep it small and away from the edges.
- One display is enough. Step 7 needs a second display; skip it if you have only one.

## Steps

1. **Permission prompt.** On a Mac where Spectacle 2 doesn't have Accessibility yet (a fresh
   install, or after removing it from System Settings > Privacy & Security > Accessibility),
   launch Spectacle 2 and press ⌥⌘← with TextEdit in front.
   *Expected:* macOS shows its Accessibility prompt for Spectacle 2. The window does not move.

2. **Menu without permission.** Click the menu bar icon.
   *Expected:* the first item is `Enable Accessibility Access…`. The window actions below it
   are greyed out. Choosing that item opens Settings on the Permissions pane, which says
   `Not granted`.

3. **Grant.** Use Open System Settings on that pane, turn Spectacle 2 on, come back and click
   Refresh. Then bring TextEdit to the front and click the icon.
   *Expected:* the pane says `Granted` without relaunching the app. The menu no longer shows
   `Enable Accessibility Access…`, and the window actions are enabled, except Next and
   Previous Display when there is only one display.

4. **Menu bar menu.** Look over the open menu.
   *Expected:* every item draws its icon, the shortcuts read correctly (the six fixed thirds
   and two thirds have none), and the menu ends with `About Spectacle 2`,
   `Check for Updates…`, `Settings…`, `Quit Spectacle 2`.

5. **Shortcuts move a real window.** With TextEdit in front, press ⌥⌘← three times, then ⌥⌘C,
   then ⌥⌘F.
   *Expected:* the window fills the left half, then two thirds, then one third of the
   screen below the menu bar; then it keeps that size and moves to the centre; then it fills
   the screen apart from the menu bar and Dock.

6. **Menu items move a real window.** Choose `Right Third` from the menu, then
   `Undo Last Move`.
   *Expected:* the window moves to the right third column, then back where it was.

7. **Second display (skip with one display).** Press ⌃⌥⌘→.
   *Expected:* the window moves to the other display, centred.

8. **Drag to snap.** Drag TextEdit by its title bar to the left edge of the screen and let go.
   Then drag it away from the edge.
   *Expected:* a preview shows while you hold it at the edge; on release the window fills
   the left half. Dragged away, it gets its earlier size back.

9. **Settings panes.** Choose `Settings…`. Click each item in the sidebar: General, Shortcuts,
   Permissions, Backup & Restore, What's New, Updates, About, Uninstall. Don't press anything
   inside Uninstall.
   *Expected:* each pane opens and draws with nothing cut off or overlapping. What's New
   shows this release's version and notes. About shows the version you installed and
   credits the original Spectacle.

10. **Record a shortcut.** In Shortcuts, click Center's shortcut (⌥⌘C) and press ⌃⌥⇧⌘K. Close
    Settings. Press ⌥⌘← so TextEdit is off centre, then ⌥⌘C, then ⌃⌥⇧⌘K. Then open
    Shortcuts again, click Center's shortcut and press ⌥⌘C to put it back. Close Settings,
    press ⌥⌘←, then ⌥⌘C.
    *Expected:* the button reads `Recording… (Esc to cancel)` until you press the keys, then
    shows ⌃⌥⇧⌘K. ⌥⌘C leaves the half-screen window where it is; ⌃⌥⇧⌘K centres it. After
    you put ⌥⌘C back, the button shows ⌥⌘C and ⌥⌘C centres the window again.

11. **A General switch.** In General, turn off `Snap windows dragged to screen edges` and repeat
    the drag from step 8. Quit Spectacle 2, open it again and open General.
    *Expected:* with the switch off the window stays where you drop it, and after the
    relaunch the switch is still off. Turn it back on before you go on.

12. **Sparkle update check.** Choose `Check for Updates…` from the menu.
    *Expected:* Settings opens on the Updates pane and Sparkle reports that Spectacle 2 is up
    to date, or offers the newer version with its release notes. No error dialog.

13. **Quit.** Choose `Quit Spectacle 2`.
    *Expected:* the icon leaves the menu bar and the shortcuts stop moving windows.

Report any step whose result differs, with a screenshot.
