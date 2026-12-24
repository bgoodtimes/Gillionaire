# Gillionaire

What all your characters are worth together.

An [Ashita v4](https://ashitaxi.com) addon for Final Fantasy XI on HorizonXI. It adds
up the gil, the items and the auction house listings of your characters, at what each
item last sold for on the AH. Prices come from [psxi.gg](https://www.psxi.gg).

It only looks: it never sends anything to the game server, and never uses, moves, buys
or sells an item.

## Install

Use **Code > Download ZIP**, then put the folder in your `addons` folder and rename it
to `gillionaire`. In game:

    /addon load gillionaire

`/gillionaire` (or `/gill`) shows and hides the window.

## API key

Prices need a free API key from psxi.gg: make an account there, then **Settings >
Account > API Access**. In Gillionaire click **settings**, paste the key with Ctrl+V and
click **Save**.

The key is stored in `config/addons/gillionaire/api_key.txt` and is only ever sent to
psxi.gg. Don't share that file.

## Use

Click **Refresh**. Nothing is looked up until you do. It reads your bags, puts every item
of all your characters on one list, each kind once, and gets the prices in one request
(two if you own more than 500 kinds). Prices less than 30 minutes old are not asked for
again, so clicking often costs nothing. The game doesn't wait for any of it.

- **Characters** - gil, items (AH listings included) and total of each.
- **Worth the most** - your 100 most valuable items. Point at one to see who has it.
- **No AH sale on record** - things psxi.gg has never seen sell. Type what one is worth
  to count it. A real sale takes over once there is one.
- **Exclude Dynamis Currency** - leaves out shells, coins and byne bills of all sizes.

What counts:

- gil, bag, safes, storage, locker, satchel, sack, case, wardrobes and your bazaar
- full stacks at the last stack price, the rest at the last single price
- AH listings at the last sale price, not at what you ask, and before fees
- not: the delivery box, temporary items, and things that can't be sold (Ex, or not
  allowed on the AH)

One odd sale can throw an item's value off, so look at the top of the list if the total
surprises you.

## Other characters

The game only loads the logged-in character's items, so each character saves a snapshot
on refresh, zoning, logout and unload. Log in to each one once with Gillionaire loaded
and it is counted from then on, with the age of its snapshot. They must all play from the
same game folder. Delete `config/addons/gillionaire/bags_<Name>.txt` to forget one.

## Auction house listings

The game only shows your listings at the AH, so Gillionaire keeps track of what you list,
take down and sell while it is loaded. For what was listed before that, open your sales
status at an auction house once and look at every page.

## License

GNU General Public License v3.0, see [LICENSE](LICENSE).
