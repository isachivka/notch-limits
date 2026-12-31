# Cards for your own programs

A background program can show a card in the notch panel instead of a menu bar icon. It describes the card, the panel draws it and sends back what the person did.

## Connection

A Unix socket, readable only by you:

    ~/Library/Application Support/NotchLimits/notch.sock

Both sides write one JSON object per line, UTF-8. One connection holds one card.

Try it from a terminal (type more lines to change the card, Ctrl-C to remove it):

```bash
(echo '{"card":{"id":"demo","title":"Demo","icon":"star","status":"Hello","tone":"ok","items":[{"type":"button","id":"hi","label":"Say hi"}]}}'; cat) \
  | nc -U ~/Library/Application\ Support/NotchLimits/notch.sock
```

## The menu bar icon rule

1. Start with your icon in the menu bar.
2. Send the whole card when anything in it changes, and every 2 seconds anyway.
3. Hide the icon while the last `shown` is less than 6 seconds old. Otherwise show it, and keep trying to connect every 2 seconds.

`shown` means the card is in the open panel and its controls can be reached. The panel answers from its main thread, so the icon also comes back when the panel hangs, not only when it quits. A quick restart of the panel fits into the 6 seconds, so the icon does not flicker.

## Program → panel

```json
{"card": {
  "id": "hush",
  "title": "Hush",
  "icon": "headphones",
  "status": "Playing LG TV",
  "tone": "ok",
  "items": [
    {"type": "toggle", "id": "enabled", "label": "Play the TV's sound", "on": true},
    {"type": "slider", "id": "volume", "label": "Volume", "value": 0.89, "min": 0, "max": 2, "text": "89%"},
    {"type": "menu", "items": [{"type": "button", "id": "quit", "label": "Quit Hush"}]}
  ]
}}
```

- `id`: belongs to the first connection that sends it, until that connection closes.
- `icon`: an SF Symbol name, or an emoji.
- `tone`: `idle` (grey), `ok` (green), `warn` (yellow), `alert` (red). Colors the icon and the status line.
- `line`: optional. `true` makes the card one narrow line across the panel that can hold menus.
- `items`: every field below is required unless marked optional. Item ids are unique within the card.

| type | fields |
|---|---|
| `text` | `label` |
| `toggle` | `id`, `label`, `on` |
| `slider` | `id`, `label`, `value`, `min`, `max`; optional `step`, `text` (the value in words), `dim` (faded, still works) |
| `button` | `id`, `label`; optional `primary`, `detail` |
| `menu` | `items`; `label` for a submenu or a pill in a line; optional `detail` |
| `divider` | |

`toggle`, `slider`, `button` and a `menu` with `detail` also take an optional `disabled`.

Where things go: the first toggle and the first menu without `detail` sit in the title line, the menu as "…". Buttons and menus with `detail` are list rows with the detail in front. Other buttons are pills at the bottom. A card with nothing but plain buttons becomes one narrow line across the panel. With `"line": true` it is a line that takes menus too: a menu with a `label` is a pill that opens it, the one without is the "…" at the end. Nothing else fits in a line. When the status is too long for it, the status is cut, not the controls.

The panel refuses a card with controls it could not draw:

- only one menu without `detail` per card, the "…" one; give the others a `detail`, or put them inside it with a `label` (in a line: only one menu without a `label`);
- in a line, only buttons and menus, without `detail`;
- no sliders inside menus, at any depth.

## Panel → program

```json
{"type": "shown"}
{"type": "error", "message": "item id \"quit\" is used twice"}
{"type": "action", "item": "volume", "value": 1.2}
```

- `shown` answers every card that was accepted.
- `error` answers a card that was not. The card is not in the panel, so keep the icon.
- `action`: a button has no `value`, a toggle sends the wanted `true` or `false`, a slider sends its number while it is dragged. Act on it, then send the card with the new state: the panel never changes a card by itself.

Read the replies: a program that lets them pile up is disconnected. So is one that sends a line over 256 KB.
