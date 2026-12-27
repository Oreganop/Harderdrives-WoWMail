# Harderdrives: WoW Mail

Use the in-game mailbox as cheap deep storage.

Mail sitting in an inbox costs 30 copper per stack to send and nothing to keep.
After 30 days unopened it bounces back to the sender, and returned mail is
deleted 30 days after that. So a "hard drive" alt can hold items for up to 59
days per send, with no bank upgrades or bags needed.

The intended setup:

```
mains ──mail──▶ relay ──mail──▶ storage alts ("hard drives")
                  ▲                    │
                  └── bounced after 30 days (deleted 30 days later)
```

## Features

- **Categories with storage characters.** Each category is a search, such as
  `(#cloth&!#armor)|#tailoring`, plus the character that stores it. The first
  matching category wins. A category with no storage character is just a
  grouping, for example "Sell on AH".
- **Inbox window.** Opens next to the mailbox. It shows every loaded attachment
  grouped by category, with a days-left badge on each item. Returned mail (which
  is deleted when it expires) has a red marker.
  - Click an item to take its soonest-expiring stack. Shift-click takes all of
    its stacks.
  - Right-click a category header to pull that category.
  - Click **Pull for &lt;character&gt;** to pull everything headed to that
    storage alt.
- **Pull order.** Attachments that fit into partial stacks already in your bags
  come first. They don't use a slot, so they are still taken when your bags are
  full. Then the soonest-expiring mail, with returned mail first when the
  expiry is the same. COD mail is skipped by default.
- **Pull limit.** By default a pull stops after 12 new bag stacks, which is one
  outgoing mail. Set the limit to 0 to pull until your bags are full.
- **Send to storage.** A panel next to the Send Mail tab has one button per
  destination. Clicking it fills in the recipient and subject, and attaches up
  to 12 matching stacks from your bags. You still press Send yourself.
  - On a character other than the relay, everything storable goes to the relay.
  - On the relay, each item goes to its category's storage character.
- **Snapshots of every mailbox.** Each time a character opens its mailbox, its
  contents and expiry times are saved account-wide. Use the `<` `>` arrows (or
  `/hdwm` away from a mailbox) to browse any character's storage. Items you
  mailed to your own characters since their last snapshot show as greyed
  "in transit" entries.
- **Search engine.** There is a built-in engine. If Baganator/Syndicator is
  loaded it is used instead, so any search that works in Baganator works here.

## Search syntax (built-in engine)

| Term | Meaning |
|---|---|
| `#cloth`, `#herb`, `#armor`, `#recipe`, `#epic`, `#boe`, `#gear`, `#reagent`, `#tailoring`, `#mining`, `#tww`, `#midnight`… | item type, subtype, quality, bind type, slot, profession or expansion keyword |
| `linen cloth` | name contains |
| `ilvl>=600`, `count>100`, `q:4`, `id:2589` | comparisons |
| `&` `\|` `!` (or `~`) `( )` | and, or, not, grouping |
| `*` | everything (a catch-all category) |

## Commands

`/hdwm` toggles the window · `/hdwm rules` · `/hdwm pull <character>` ·
`/hdwm stop` · `/hdwm forget <character>` · `/hdwm help`

## Limits

- The client loads up to 100 mails at a time. Mail beyond that can't
  be seen or pulled until loaded mail is cleared and the inbox is refreshed (the
  server allows about one refresh a minute). The window shows how many mails
  are loaded and how many are waiting.
- Snapshots and in-transit tracking only know about characters that have logged
  in with the addon enabled.
