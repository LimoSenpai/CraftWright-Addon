# CraftWright

A World of Warcraft addon for crafters.

**CraftWright finds customers for your crafters.** It reads chat, tells you when someone is looking for something you can craft, and sends your reply with one click.

![The banner for a new request](docs/images/banner.png)

## Main features

- **Orders from chat.** A banner and a sound tell you when a request matches one of your recipes. Left click sends your reply, right click dismisses it. All your characters on the same or a connected realm share the list of customers.
- **One reply for several items.** If a message links more than one item, CraftWright checks them all and answers in one go.
- **All your professions in one place.** See concentration, cooldowns and unspent points of all your crafters. Recommended Patron orders are listed too: you add no materials, or the reward has a Glimmer or Flicker. A reminder at login tells you whose concentration is full.

  ![The Professions page](docs/images/professions.png)

- **Order History with tips.** See your past customers and what you earned. When you finish a customer's crafting order, the tip is filled in for you.
- **Spark gear stands out.** Requests for epic gear that needs a spark are shown in purple.
- **See what people want.** Lists and graphs show which items are asked for, and how often.
- **Linked accounts.** One account can scan chat for the others.

**Nothing is sent to a player without your click.**

## What is different from CraftScan?

CraftWright is based on [CraftScan](https://github.com/stevin05/CraftScan) by Stevin. Reading chat, the banner, the customer list, the item statistics and linked accounts come from there.

**You can keep your setup.** If CraftScan is installed when you start CraftWright for the first time, a window offers to import your crafters, recipes, replies, search words and item statistics. Later, you find the import in the options, under "Other addons". Open orders and linked accounts are not imported, and your data in CraftScan stays as it is.

**New**

- The Professions page, with recommended Patron orders and the login reminder
- Order History, with automatic tips
- Every linked item in a message is checked, not only the first
- Purple alerts for spark gear
- A small window that asks whether to scan chat for a recipe you have just learned
- A data broker entry for EllesmereUI DataBars and other broker displays.
- A minimap button, and your choice of what each click on the CraftWright button does

**Changed**

- A new Config window: one list per profession, a switch for every recipe, a search, and a preview of your reply

  ![The Config window](docs/images/config.png)

- A separate options window that also opens in combat
- A new look, which also matches EllesmereUI if you use it

**Removed**

- The "Find Crafter" button for customers, and the shared chat channel it needed

If you need it, CraftScan is the better choice for you.

## Getting started

1. Open each of your professions once. CraftWright then asks whether to scan chat for its recipes.
2. To turn single recipes on or off, click "Chat Orders" in the profession window, then "Config".
3. To try it, go to an inn or a city and type "LF" and a link of an item you offer in /say. A banner should appear.

`/cwr orders` opens your orders, and `/cwr config` opens your recipes. Key bindings are under Options > Keybindings > CraftWright.

To see recommended Patron orders, open the profession once at a crafting table with each character.

## Credits

Thank you to Stevin, who came up with CraftScan and wrote most of what CraftWright is built on. CraftWright is a separate project, so please report problems on [GitHub](https://github.com/LimoSenpai/CraftWright-Addon/issues) and not to the author of CraftScan.

## Licence

MIT, like CraftScan. See [LICENSE](LICENSE). The bundled libraries have their own licences, see [THIRD-PARTY-LICENSES.txt](THIRD-PARTY-LICENSES.txt).
