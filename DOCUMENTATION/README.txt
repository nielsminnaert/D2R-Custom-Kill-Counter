CUSTOM KILL COUNTER v1.0
Diablo II: Resurrected — modding tool

REQUIREMENTS
Windows x64, Windows PowerShell 5.1, .NET 10 SDK and Desktop Runtime,
MSYS2 UCRT64 with GCC and binutils (expected at C:\msys64\ucrt64\bin),
D2RLoader 1.3.1-beta and an extracted mod data directory.
This is a source distribution: BUILD.bat builds the GUI and plugin locally.
Tested by the mod author on D2R file version 3.4.29496.0.
Use offline characters only. Back up your mod and character saves first.

REQUIRED FILES (relative to the active mod data directory)
global/excel/: cubemain.txt, uniqueitems.txt, itemstatcost.txt,
properties.txt, skills.txt, states.txt.
Missing global/excel/base/ copies of these tables are created automatically.
local/lng/strings/item-names.json
hd/items/uniques.json
global/ui/layouts/hudpanelhd.json
For complete item selection, also provide global/excel/ files:
misc.txt, armor.txt, weapons.txt, itemtypes.txt, setitems.txt.
Optional: treasureclassex.txt is read only to improve reward catalog filtering;
it is not required for generation and is never modified.
No existing CKC entries are required. The tool seeds missing CKC entries.
This is not a standalone mod or a game-data extraction utility.

INSTALLATION
1. Extract the archive to a writable folder outside the game data directory.
2. Close D2R. Run BUILD.bat, then open CKC Generator.exe.
3. Select the active mod DATA directory and D2RLoader plugin directory.
4. Configure the charm, tiers, increasing milestones and rewards.
   The bundled configuration is a small example with empty reward fields.
5. For charm recovery, select Create custom recipe, starting at Tier 1.
   Avoid other recipes that directly create a normal CKC charm.
6. Click Generate & Apply. This prepares the tables, JSON, sprites, plugin
   and its INI. Restart D2R and test on a disposable offline character.

USAGE
Choose Small (cm1), Large (cm2) or Grand (cm3) Charm. The generator selects
matching tier sprites automatically. Thirty designs and their Low-End
counterparts are included. Existing sprite files are not overwritten.
To replace an older design, back up and remove its existing sprite files
before generating. Standard sprite paths are enforced in this release.
Existing charms may retain their old appearance after changing charm type;
creating a replacement charm ensures the correct sprite is displayed.

Configure 1–10 tiers and 1–10 milestones per tier, optional difficulty
restrictions and rewards. Cube the charm after reaching a milestone.
A replacement charm restores the active tier and kill count but forfeits
remaining rewards in that tier. Reach its final threshold and cube to
advance without a reward. Subsequent tiers have normal rewards again.
Repeated cubing of a recovered charm may have no effect.
All CKC charm variants are non-spawnable and share a carry1 group.
The generator allocates a free group (minimum 1500) and retains it
while it remains valid and conflict-free.

HUD SETTINGS
Choose visibility, orientation and colors. Both horizontal and vertical
HUDs intentionally use fixed, compact layouts for a clean and consistent
appearance. Additional positioning and sizing options may be introduced
in future updates based on community feedback.
Restore HUD Defaults resets display settings. Apply HUD Settings applies
changes; restart D2R. After switching mods, run Generate & Apply first.
The HUD can also be toggled in-game (default Y).

MOD CONFIGURATIONS AND BACKUPS
Each mod directory has its own saved configuration. A new mod starts with
 defaults; returning to a known mod restores its previous settings.
CKC_Backups stores original changed files and up to three recent dated
backups per mod. These are not complete mod or save backups.
Do not change tier/stat IDs on existing saves without backups.

KNOWN LIMITATIONS
Some aura kills may not count. The HUD is the milestone progress display.
Internal CKC TEST recipe identifiers are retained for compatibility and
cleanup. The bundled SDK license is included in SDK-LICENSE.txt.

LIVE HUD PREVIEW
The preview updates when HUD colors or orientation change. Select In progress,
Reward available or Completed to inspect sample kills and milestones.
Restore HUD Defaults also updates the preview. No game launch or generation
is needed to preview settings. The preview is illustrative, not pixel-identical
to the in-game HUD.
