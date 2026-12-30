# CraftWright

## Unreleased

- CraftWright is now a data broker, so it can be added to EllesmereUI DataBars (in its Plugin list) and other broker displays. A click opens or closes Chat Orders, a right click the options.
- With LimoUI, CraftWright's page has a 'Release Notes' button.
- With LimoUI installed, CraftWright's settings are a page in the LimoUI window, and every button that opened them opens that page. Without LimoUI nothing changes.
- Worth learning: the list scrolls, so you can reach every item.
- Worth learning: the item tooltip and the 'Equipped' comparison no longer cover the list.
- Switches have a dark knob on very light class colors, such as Priest, so it stays visible.
- 'Professions' asks you to check the Patron orders when they have not been updated for a day: 'Check Patron Orders' if none are left, or an exclamation mark beside the number if some are. The mark that says you can point at the number is now a magnifying glass.
- The release notes window highlights what is new in yellow.
- The release notes window can be shared with other LimoUI addons: if several were updated, one window opens with a list of them at its left.

## 1.1.0

- The orders list shows concentration: what the crafter has now, and about how much the craft needs for the highest quality, such as '655 / ~312'. Green means there is enough. Yellow means there is not enough yet, or that the highest quality is out of reach, and then it says which one you can get, such as 'Q4'. The needed amount comes from the game itself, for the best materials with a crest and the usual extras. Point at the order to see it without extras and with the cheapest materials, and how long until there is enough. Open each profession once with each crafter to fill it in. Until then you see a '?'.
- While the graph is open, the orders list hides the profession, so that there is room for the names.
- The minimap button has the red anvil icon of CraftWright.
- A customer who wants more than one, such as '2x [Signet]' or '[Signet] x3', shows as '2x' in the orders list and on the alert.
- 'Professions' says when the Patron orders of a profession were last updated, and how many are recommended. An info mark beside the number on a profession's box shows that you can point at it.
- A left click on the floating button or minimap button opens the orders when another tab of the window is open, or when the profession window covers it, instead of closing the window.
- The window for full concentration opens at most once a day for each character.
- Replies and whispers use Blizzard's new chat functions.
- Worth learning: the requested items none of your characters can make, on a tab of its own that you can sort by each column, and with a checkbox in Analytics Options that leaves only those in the request list. The tab can be turned off in the settings.

## 1.0.0

The first public release. CraftWright is based on [CraftScan](https://github.com/stevin05/CraftScan) by Stevin.

### Compared to CraftScan

- New: the Professions page with recommended Patron orders (you add no materials, or the reward has a Glimmer or Flicker), Order History with tips, purple alerts for spark gear, a reminder at login for full concentration, and a minimap button. Every linked item in a message is checked, not only the first.
- Changed: the Config window has one list per profession, a switch for every recipe, a search and a preview of your reply. The options have their own window, which also opens in combat. All windows have a new look.
- Removed: the 'Find Crafter' button for customers, with the shared chat channel it needed.
- You can take over your setup from CraftScan: crafters and their recipes, replies, search and ignore words, alert options, ignored players and item statistics. If CraftScan is installed when you start CraftWright for the first time, a window offers it and guides you through it. Later, you find it in the options, under 'Other addons'. CraftScan has to be on while you import, and can be turned off by itself afterwards. What you already set up in CraftWright stays, unless you choose to replace it, and the data of CraftScan is never changed. Not taken over: open orders, commission texts and linked accounts.
- 'Getting Started' has a button that shows this in the game.

### Since 0.5.0

- New pop-up when you learn a recipe that customers can order: one click on 'Scan it', and CraftWright scans chat for it. If you learn several, they are in one list, each with its own switch. In combat it waits until the fight is over. For a new profession it asks you to open it once, and then shows its recipes. It also asks the first time a character opens a profession that has no recipes turned on or off yet. Drag it to move it. You can turn it off in the options.
- Order History fills in the tip by itself when you finish a customer's crafting order. It is what you get after the game's cut. The customer must have asked for that item, or only for the profession, in the last 7 days. If they order the same item again, the tip is added. A tip you entered yourself is never changed, and tips you get by trade or mail still have to be entered.
- Customers stay in the list while you talk to them: at least 30 minutes after the last whisper, from either of you. If you replied and they have not answered yet, the time starts again with your whisper. If someone you talked to has already left the list and whispers you within a day, their order comes back.
- Sound is on from the start for new crafters. Under 'Alert sound', the options now say how many crafters have it on, with a button to turn it on or off for all of them. Your own crafters stay as you set them.
- The default alert sound can be heard now. It was silent. It is also always in the list of sounds, so you can go back to it.
- The default search words work in all languages. 'LF', 'LFC' and 'WTB' are found everywhere, next to the words of your language. Before, many requests were missed, for example in German, Spanish, Korean, Russian and Chinese. If you already use CraftWright, your own words stay as they are.
- If CraftScan is on too, the 'Chat Orders' tabs of both addons are next to each other in the profession window. Before, one covered the other.
- 'Getting Started' and the release notes stay open when you log in. The game closed them again right after they opened.
- Selecting a recipe of an expansion that your character has not learned no longer causes an error. CraftScan has the same error.

## 0.5.0

- The list of crafters has its own tab, 'Crafters', next to 'Professions'. Its columns now say what the check box and the icons do, and the names show the whole realm. Linked accounts are there too. Orders, Order History and Professions use the full width of the window.
- 'All crafters' stays above the orders, to turn scanning and alerts on or off for everyone.
- The name is now spelled 'CraftWright' everywhere you see it, in all languages. Your settings and orders stay as they are.
- The graph of an item's requests opens in a panel at the right of the window, not on top of the lists. Below it are the item's numbers and its last request. Click another item to switch to it, and the X or the same item to close it. The graph stays open when new requests come in, and keeps the time range when you switch items. While it is open, item tooltips open over the other list, so they don't cover it.
- The lists, bars and boxes in the window line up, with even gaps between them. The column titles of the orders, the statistics and Order History are in the box of their list, above a thin line, and 'Item' starts right above the item icons.
- The graph no longer causes an error when you zoom, use a range button or zoom back out. A click without dragging no longer zooms into an empty graph.
- Right-clicking an item in the statistics list no longer causes an error, so you can assign a profession and clear data again.
- CraftWright is in the 'LimoUI Suit' category of the addon list, with a new icon.

## 0.4.0

- The options have their own window, in the look of the rest of CraftWright, and it also opens in combat. 'Settings' in Chat Orders, the minimap button and the clicks on the CraftWright button lead to it. Your settings stay as they are. The game's own options only have a button that opens it.

## 0.3.1

- Every item linked in a message is checked, not only the first. 'LF [A] [B]' is now found if you can only craft B. If you can craft several of them, each gets its own order in 'Chat Orders'. There is still one banner per message, with '+1' behind the item if there is one more order, and one click answers all of them in one whisper.
- New 'Tip text' under 'Replies' in the Config window. It is added once at the end of every reply, however many items the reply is about.
- A reply that is too long for one whisper is split after a sentence if possible, and never in the middle of an item link.
- CraftWright looks better without EllesmereUI: lists, boxes and pages have proper borders, the Chat Orders window has its title, and Alchemy and Enchanting are in colors you can read. The banner fits its text.
- New option 'Match EllesmereUI', if you have it installed. Turn it off for the game's own look. A change needs a reload.
- New reminder at login: a small window says whose concentration is full and who to log in next. It only opens when something is full. Drag it to move it, and it stays there for all your characters. You can turn it off in the options.
- Right-click the CraftWright button to open or close Professions, Shift + left-click it for Config, and Shift + right-click it for the options. Each of the three has an option to pick Professions, Order History, Config, the options or nothing. A click on the icon itself no longer counts as a click on the banner.
- A second right-click on the minimap button closes the options again.

## 0.3.0

- Professions: each profession shows how many recommended Patron orders are waiting, also for your other characters. With these, you don't have to add any materials, or the reward has a Glimmer or Flicker in it. The game only lists them at a crafting table, so open the profession there once with each character.
- Professions: a 'Patron orders' button opens the game's own list of them. It is there for the professions of the character you are playing, and works at a crafting table.
- New options for the CraftWright button: show it while scanning chat (as before), only for new orders, or always. It can also hide in combat and in instances.
- The size option of the button is now called 'CraftWright button size'. The button stays in its place when you change it, and shows for a moment so you can see it.
- The option 'Show button height' is now called 'Move "Attach CraftWright" Button', and has a tooltip.
- New option for a minimap button, off by default. Click it to open or close Chat Orders, right-click it for the options, and drag it around the minimap to move it.
- Marked for game version 12.1.7.

## 0.2.0

The first version. CraftWright is based on [CraftScan](https://github.com/stevin05/CraftScan) by Stevin.

### What is different from CraftScan

- New Config window: one list per profession, a switch for every recipe, a search, and a preview of your reply.
- Gear that needs a spark is recognized and shown in purple, also in the banner.
- Order History: past customers, with tips and totals.
- Professions: concentration, cooldowns and unspent points of all your crafters.
- Matches EllesmereUI, if you use it.
- Newly learned recipes are noticed without a reload.
- New windows for the first steps and for the release notes.
- Removed: the 'Find Crafter' button for customers, and the shared chat channel it needed.
- Nothing is sent to a player without your click.
