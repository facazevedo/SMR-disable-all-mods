# Disable All Mods

Surviving Mars Relaunched interface mod that adds two text buttons immediately
to the right of the `N mods subscribed` count on the **Installed Mods** page of
the Mod Manager.

- **Disable all mods** remembers every enabled mod in the playset (each by its
  source: local, Steam or Paradox), disables all of them except
  `Disable All Mods`, and changes the caption to **Reenable previous mods**.
- **Reenable previous mods** disables whatever was enabled since, re-enables
  every remembered mod that is still subscribed, keeps this mod enabled, clears
  the snapshot, and changes the caption back.
- **Delete all mods**, to the right, shows a **Warning** with **OK** and
  **Cancel**: all mods will be deleted except `Disable All Mods`, local mods
  are permanently deleted from the local Mods folder, and Steam and Paradox
  mods are unsubscribed. OK does for every other mod what its trash button
  does (`ModManagerButtonSubscribeBase`): the mod is disabled, a Steam or
  Paradox mod is unsubscribed (`ModManager:UnsubscribeMod`), and the game's
  uninstall queue (`ModManager:QueueUninstall`) removes its files. Developer
  mods, which the trash button cannot delete either, stay. Mods that are
  deleted leave a pending **Reenable previous mods** snapshot.
- **Options > Mods > Disable All Mods** holds **Info**, which describes the
  mod, and two checkboxes that are off by default and never saved:
  **Unsubscribe mods from Steam** and **Unsubscribe mods from Paradox**.
  Ticking one checks that the account is connected (Steam:
  `IsLoggedIn` of the Steam provider; Paradox: signed in to the Paradox
  account) and otherwise shows a warning asking you to connect. When connected,
  a **Warning** with **OK** and **Cancel** names how many mods will go. OK
  unsubscribes every mod of that source that is not enabled in the game: the
  disabled playset entries, plus installed mods of that source that are not in
  the playset. `Disable All Mods` and the mods a pending **Reenable previous
  mods** snapshot will enable again are kept. Each mod goes through
  `ModManager:UnsubscribeMod` and, when installed, `ModManager:QueueUninstall`,
  because the game hides its Steam and Paradox functions from mods. Keep the
  game running until the mods leave the Mod Manager, since the game does not
  keep its uninstall queue across a restart. The checkbox turns itself off again
  after OK, Cancel or a message.
- The **Mods** category is shared with the author's other mods (for example
  Copy & Paste): each mod reuses the category if another mod or the game made
  it, adds one entry, and keeps the entries sorted A to Z. The entry, the
  category it created and the sort hook are removed when the mod unloads.
- The buttons and the warning follow the game's language. Their texts are in
  `Mod/Code/dam_text.lua` with stable translation IDs; `Mod/Localization/`
  holds one table per official language besides English (Brazilian, French,
  German, Polish, Russian, Schinese, Spanish, Turkish), registered as
  `ModItemLocTable` items. **Warning**, **OK** and **Cancel** reuse the game's
  own translations (IDs 6899, 6900, 1000909).
- Changes are made in the game's playset, exactly like the Enable toggles. When
  the Mod Manager closes, the game applies them: it syncs the change to the
  Paradox account, saves, and reloads mods. The load order is the playset's own.
- The snapshot uses the game's supported per-mod persistent storage, so it
  survives a restart. Snapshots taken by version 14 (mod ids) are still restored.
- Turning **Disable All Mods** off in the Mod Manager while a snapshot is
  pending first re-enables the remembered mods, so closing the Mod Manager
  applies both changes together. When the mod unloads it removes its button and
  restores both wrapped game functions. If it is unloaded any other way, the
  playset is left as the game applied it and the snapshot stays stored for the
  next time the mod is enabled.
- When more than one copy is installed and loaded (for example a Steam or
  Paradox subscription next to a local copy), only the copy the game loads
  last runs; the others add nothing. Mod globals are shared by every copy and
  the last copy loaded owns them, and every copy receives `ModUnloadLua` for
  the shared id, so before version 21 deleting one copy failed with
  `Attempt to use an undefined global 'DAM_Lifecycle'`.
- Saved games never require this mod. It changes only the interface and adds
  nothing to a colony, and since version 24 `metadata.lua` sets
  `optional_mod = true`. The game records that flag for each mod in a save
  (`GetLoadedModsSavegameData`), and `GetMissingMods` skips optional mods, so
  a save loads without **Disable All Mods**, and with no missing-mod warning,
  whether the mod is disabled or uninstalled. A save made with version 23 or
  older still names the mod as required if the mod is uninstalled (a disabled
  copy that is still installed is enough); saving it again once with version 24
  loaded removes that requirement.

The canonical mod version is `Mod/metadata.lua`.

Version 24 is published on Steam and Paradox Mods (Paradox version 7). Both
stores ship the same version 24, and Paradox shows it as the whole number
`24`: the upload sent the version number itself instead of the Mod Editor's
`0.00-024` format, and recorded the new Paradox version without the editor's
version + 1, which had made Paradox and Steam differ up to version 22. It
targets Surviving Mars Relaunched **1.2** (Lua revision 411514),
whose playset mod manager replaced the old Installed Mods template,
`ModUI_Entry`, and `TurnModOff`. The mod now:

- adds its button when `ModManagerMainContent` opens the Installed Mods
  (`playset`) page, next to the `idModsCount` label;
- edits `ModManagerContext.edited_playset` (the active playset) through
  `ModManagerPlayset:SetEntryEnabled`, which stamps changes for Paradox sync;
- wraps `ModManagerPlayset:AsyncDisableMod`, the Enable toggle's disable path,
  to restore the remembered mods before this mod is disabled.

The required Lua revision remains `350453`, matching the game's own
`ModRequiredLuaRevision`.

Version 24 was tested on Surviving Mars Relaunched **1.2.1** (Steam build
27381670, Lua revision 413407) in both the retail (`Mars.exe`) and debug
(`MarsDebug.exe`) builds, with the Machine Utopia DLC (`alan`) active: the
Installed Mods buttons, the Delete warning, the Options > Mods page, unloading,
and a save made with the mod that loads with no warning in both builds after
the mod is turned off. The Mods category was also checked next to Copy & Paste.

Run the local regression checks with Lua 5.4:

```powershell
lua tests/dam_unit_test.lua
lua tests/dam_payload_test.lua
lua tests/dam_multi_copy_test.lua
lua tests/dam_game_reference_test.lua 'C:/Program Files (x86)/Steam/steamapps/common/Project Spark/ModTools/Src'
```

The game-reference test reads the supplied installation without modifying it.
It checks the Mod Manager structures the mod relies on and runs the mod
against the game's own playset methods with engine services stubbed; it does
not replace manual in-game verification.

For an in-game check under smr-harness, work on a clone of the playset
(`g_ModManager.active_playset = g_ModManager.active_playset:Clone()`) and put
the real playset back before the Mod Manager closes: the button changes the
shared playset, which the game saves to the account and syncs to Paradox.

The publication build keeps all diagnostic and operation-audit logging disabled.

`Mod/` is the complete ModTools-compatible payload. It contains `metadata.lua`,
`items.lua`, the ordered `ModItemCode` scripts under `Code/`, and the publication
assets under `Images/`. Publish or deploy the contents of `Mod/`.

## Manual verification

1. Enable **Disable All Mods** and at least two other mods.
2. Open **Mod Manager > Installed Mods**.
3. Confirm the button appears directly after the `N mods subscribed` count, and
   not on **Browse All**.
4. Press **Disable all mods** and confirm every other toggle shows Disabled.
5. Close the Mod Manager so the game applies the selection, and confirm only
   **Disable All Mods** remains enabled.
6. Reopen Installed Mods and confirm the caption is
   **Reenable previous mods**.
7. Press it, close the Mod Manager, and confirm the prior mods return.
8. Repeat both operations to verify the button is added once and confirm the
   newest game log contains no `[Disable All Mods]` messages.
9. Press **Disable all mods**, turn **Disable All Mods** off with its toggle,
   close the Mod Manager, and confirm the remembered mods return while the
   button is gone.
10. Only with throwaway mods: press **Delete all mods**, confirm the warning
    names the count and the local Mods folder, press **Cancel** and confirm
    nothing changed, then press it again, press **OK**, and confirm every
    other mod leaves Installed Mods and its local folder is removed.
11. Open **Options > Mods** and confirm **Disable All Mods** is listed in A to Z
    order with the other mods' entries. Open it and confirm **Info**, then
    **Unsubscribe mods from Steam**, then **Unsubscribe mods from Paradox**,
    both unticked. Open **Info** and read the description.
12. Tick **Unsubscribe mods from Steam** and confirm the warning names the
    count. Press **Cancel** and confirm the box is unticked and nothing changed.
    Signed out of Steam or Paradox, confirm the box shows the connect message.
    Press **OK** only if you want those subscriptions removed, keep the game
    running, and confirm they leave the Mod Manager and the Steam subscription
    page.
13. Start a colony with the mod enabled and save it. Turn the mod off (or
    uninstall it), restart, and load that save: it must load with no
    "missing or outdated mods" message.
