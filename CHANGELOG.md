# Changelog

## v1.5.1 — 2026-12-25

- Fixed: a profession in a bar drawer stopped working when you learned its next rank (Journeyman, Expert, Artisan), and had to be put in again. It now goes on to the new rank by itself. Professions already in your drawers are put right at login
- The same for any other spell whose old rank is taken away when you learn the next one, such as the abilities of a pet. A lower rank you put in on purpose still stays that rank for as long as you have it

## v1.5.0 — 2026-12-23

- New: bar drawers. A **Bar** button in the drawer, next to Set, makes a button for your action bar that folds out a column of whatever you put in it: spells, items, macros, mounts, toys, pets and equipment sets. Click one and it is used, and the column closes. It opens and works in combat too
- Fill it with the Add buttons in its window (your spells, bags, macros, mounts, toys, pets and sets, with a search), or drop things on the window, on the open column or on the drawer's button on the bar. Up, Down and Remove for everything in it
- Up to eight drawers for each character, each with its own picture. "Put it in a free bar slot" places one for you; "Close after use" can be switched off, then the column stays open until you click its button again
- It shows cooldowns, how many you have left and what you cannot use now. A spell put in at its highest rank follows new ranks by itself
- The column opens up from a low bar, down from a high one and beside an upright one, and starts a second column when the screen has no more room
- This version has a new file: restart the game once after updating, a /reload is not enough

## v1.4.1 — 2026-12-23

- Addon macros on your action bars no longer show a grid of small pictures. Some addons keep several pictures of their button in one file (normal, pressed, lit); the macro and the Set window now show only the one the addon's own button shows

## v1.4.0 — 2026-12-04

- Addons with no minimap button of their own now get one in the drawer too. Some addons only have an entry in the game's add-on menu by the minimap, or make their minimap button only for some classes (Hunter's Field Guide shows its button to hunters only). Button Drawer now makes a drawer button for every entry in that menu whose addon has no button in the drawer. It shows the addon's own icon, and clicking it does the same as clicking the addon in the game's menu
- An addon that has its own minimap button gets no second one. These new buttons can be switched off and moved in the Set window like any other button

## v1.3.4 — 2026-11-22

- On your action bars, each addon macro now shows the same picture as that addon's button in the drawer, its author's own art. A macro itself can only hold a game icon (that one still shows in the /macro window); Button Drawer paints the addon's picture over it on Blizzard's action bars

## v1.3.3 — 2026-11-22

- Macros for addons with their own minimap art no longer all share the gizmo icon. GearQuest gets a helmet, ForeverDungeonJournal a book, Goldwright a coin; any other such addon gets its own icon from a list of ten, no two the same
- Existing macros get their new icons by themselves at login, and again each time you press a Macro button

## v1.3.2 — 2026-11-22

- Macros no longer turn into a green square after a while. They were made with the question mark icon, which the game treats as "pick the icon from the macro text"; `/click` and `/bd` give it nothing to pick. Each macro now gets a fixed icon: the addon's own icon when it is a game icon, otherwise a gizmo; a note for the Lua errors macro, a wrench for the Settings macro
- Macros made by 1.3.0/1.3.1 are fixed by themselves 12 seconds after login; nothing to redo on your bars

## v1.3.1 — 2026-11-20

- Set window: the "stays on the minimap" note no longer runs into the Macro button

## v1.3.0 — 2026-11-20

- Macros for your action bars: every addon in the **Set** window has a **Macro** button. It makes a macro that clicks that addon's minimap button (`/click <button>`, with the addon's own icon) and puts it on your mouse; one click on an action bar slot puts it there. Pressing it opens the addon's window like a click on its minimap button
- Two more buttons in the Set window make macros for Button Drawer's own Lua error window and Set window
- Macros are account-wide (character macros when the account list is full); pressing Macro again updates the same macro instead of making a second one. Not possible in combat

## v1.2.6 — 2026-11-20

- Goldwright's button goes into the drawer: Goldwright keeps its minimap button hidden by default (it lives in the game's add-on menu), so Button Drawer switches that button on at login and collects it

## v1.2.5 — 2026-11-08

- Dragging the minimap button: the button (and the drawer with it) no longer keeps following the mouse after you let go; the drag now stops as soon as the mouse button is up or the button is hidden
- A temporary minimap recorder from 1.2.4 is gone again, and its saved log is cleared at login

## v1.2.2 — 2026-10-19

- New **Mark All** button in the error window: every error at once, newest first, marked so one Ctrl+C copies them all. It stays marked until you press another button
- Lua errors survive a /reload: the errors from before the reload come back in the window (a fresh login still starts empty)

## v1.2.0 — 2026-10-12

- The error window shows one Lua error at a time, newest first, with **Previous** and **Next** buttons to go through them; the title says which one you are on and how often it happened. A new error arriving does not move you off the one you are reading
- The Copy button made the game report "ButtonDrawer was forbidden from calling UNKNOWN()" at every press: the game keeps the clipboard for its own UI. It is now **Mark**: it marks the error shown, and Ctrl+C copies it

## v1.1.2 — 2026-10-11

- On a square minimap (any addon that reports the minimap's shape) the drawer button sits outside the square instead of inside its corner

## v1.1.1 — 2026-10-10

- Icons in the drawer are fully lit: buttons made with LibDBIcon were drawn underneath the drawer's panel and looked greyed out, and addons that fade minimap buttons until the mouse is on the minimap (Leatrix Plus "Hide addon buttons") no longer fade them in the drawer
- A frame that is only named like a minimap button, such as another addon's own minimap, is no longer pulled into the drawer (it left an empty cell and hid that minimap)
- Manage window: a scroll bar beside the button list
- Lua errors window: a Copy button that puts the whole report on the clipboard

## v1.1.0 — 2026-10-08

- Manage window (the Set cell in the drawer, or /bd config): every button with On, Up and Down, icon size, columns, open on mouse-over; the drawer opens away from the screen edges; its button turns red while there are Lua errors

## v1.0.2 — 2026-10-06

- Collects every addon button on the minimap, not only ones with typical minimap-button names; opening the drawer rescans for late buttons.

## v1.0.1 — 2026-10-06

- The drawer is now a plain toggle: it stays open until you click the button again, instead of closing when the mouse leaves.

## v1.0.0 — 2026-10-06

- First release for WoW: Forever.
