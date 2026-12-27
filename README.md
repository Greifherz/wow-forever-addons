# WoW Forever Addons

Small, single-purpose addons for **World of Warcraft Forever** (interface 16001).

| Addon | What it does |
|---|---|
| [AggroWatch](#aggrowatch) | Threat on every mob you're fighting, in a window and under each nameplate. |
| [Book of Grudges](#book-of-grudges) | A guild-shared list of players who wronged you, shown on their tooltip. |

## Installing

1. Click **Code → Download ZIP** on this page and unzip it.
2. Copy the `AggroWatch` and/or `BookOfGrudges` folders into
   `World of Warcraft\_forever_\Interface\AddOns\`.
3. Restart the game, and check the addons are enabled in the AddOns list at character select.

## AggroWatch

A threat meter for tanks and the people they protect. Every mob your group is fighting gets a bar
in a small window and a strip under its health bar, so you can tell which of several look-alike
mobs needs attention. Turn on enemy nameplates to see the strips.

**When you're tanking**, the bar shows how close the next player is to pulling each mob from you:
green, then yellow, orange, and red past 110% (a melee attacker pulls there; ranged at 130%).

- A mob a non-tank has blinks red: taunt that one.
- A mob another tank has turns dark blue. Other tanks don't count toward your bars.

**When you're not tanking**, the bar shows your threat as a percentage of the tank's, in the same
colours. A mob on you blinks red ("ON YOU"), and so does one on another non-tank.

**Who counts as a tank:** anyone who picked the tank role, or a raid's main tank (`/maintank Name`).
You also count when you're in Defensive Stance or Bear Form, or a paladin with Righteous Fury.

On Forever, addons can only read exact threat numbers on your target. For the other mobs the game
still draws the bars and percentages, but the addon can't read them, so the trend arrow and the
headline percentage only appear for your target.

| Command | |
|---|---|
| `/aggrowatch` | Unlock the window to drag it; type it again to lock. |
| `/aggrowatch debug` | Print a snapshot of what the meter sees. |
| `/aggrowatch log` | How many fights are recorded. |

AggroWatch keeps a short record of your last 10 group fights in its saved variables, for
troubleshooting. It never leaves your computer.

## Book of Grudges

Write down the players who wronged you, and see the grudge whenever you hover over them. The book
is shared with every guildmate who has the addon: entries and removals sync over the guild addon
channel, and each guild has its own book.

| Command | |
|---|---|
| `/grudge` | Open the book. |
| `/grudge add <first name> <last name> <what they did>` | Add or update a grudge. |
| `/grudge remove <first name> <last name>` | Remove a grudge. |

Forever characters have a first and a last name and no realm, so grudges use both names.

## License

[MIT](LICENSE)
