# Scrobbler

Last.fm scrobbling for Omarchy. Same media source as the bar’s Media widget — a real PipeWire stream, not a leftover MPRIS player.

![Scrobbler panel on an empty Omarchy desktop](docs/desktop.png)

The bar icon is optional. Turning it off does not stop scrobbling.

## Install

```bash
omarchy plugin add https://github.com/Xn4m3d/omarchy-scrobbler.git --enable
```

Omarchy asks **left / center / right** for the icon.

![Connected panel](docs/panel-card.png)

## Connect Last.fm

![API setup](docs/setup.png)

1. Create an API account at [last.fm/api/account/create](https://www.last.fm/api/account/create). Leave the callback URL blank.
2. Paste the API key and shared secret → **Save** → **Authorize**.

Keys stay in `~/.config/omarchy/scrobbler.json` (`0600`), never in `shell.json`.

Reopen the panel without the icon: `omarchy-shell shell summon xn4m3d.scrobbler`

## What it scrobbles

Last.fm rules: longer than 30 seconds, and half the track or four minutes, whichever comes first.

By default it also skips browsers, ads, and players that are not actually outputting audio.

## Remove

```bash
omarchy plugin remove xn4m3d.scrobbler
```

Optional leftovers:

```bash
rm -f ~/.config/omarchy/scrobbler.json
rm -rf ~/.local/state/omarchy/scrobbler
```
