# TV Box（影音盒）

Turn an old Mac plugged into a TV into a lightweight streaming box with an Apple TV–style home screen. One native Swift file, no Xcode project, runs on Intel and Apple Silicon (macOS 12+). Built to give a 2013 MacBook Pro a second life.

把接電視的舊 Mac 變成看片機：Apple TV 風格首頁、一次只開一個網站、回首頁就釋放記憶體，手機當遙控器。單一 Swift 檔，不用 Xcode 專案，Intel 和 Apple 晶片都能跑（macOS 12 以上）。

## Screenshots

<p>
<img src="screenshots/home.jpg" width="68%" alt="Home screen">
<img src="screenshots/remote.jpg" width="28%" alt="Phone remote">
</p>

Home screen (backdrop and site icons are your own images, see below) and the phone remote.

## Features

- tvOS-style home: large backdrop, frosted dock, "continue watching" row with snapshots
- One site at a time; going home destroys the web view to free memory (memory guard reloads if a page grows too big, but never while playing)
- Arrow-key navigation on regular websites (white focus ring, Enter to click), per-site zoom for couch viewing
- **Phone remote**: built-in web server on port 8800 with a 4-digit PIN; works over Tailscale when you're away from home Wi-Fi
- Search straight into the current site (Netflix, YouTube, Spotify, Apple Music, StreetVoice)
- Sleep mode: dims the external display via gamma
- Auto-moves to the TV when it's connected, prevents sleep while playing, launch at login
- Add your own sites; weather widget (Open-Meteo, no account)
- `/diag` and `/sys` endpoints (local and Tailscale only) for remote debugging

## Build

```sh
zsh build.sh      # outputs 影音盒.app and 影音盒.zip
```

## Your own artwork

Brand logos and backdrop photos are not included. Put your own images in `icons/` before building:

- `<key>_1024.jpg|png` square icon, `<key>_tile.png` full card, `<key>_hero.jpg` home backdrop
- keys: `elta`, `netflix`, `youtube`, `spotify`, `applemusic`, `streetvoice`

Without them, cards fall back to drawn tiles and color gradients.

## Weather location

```sh
defaults write local.tvbox.app weather.lat 25.04
defaults write local.tvbox.app weather.lon 121.56
defaults write local.tvbox.app weather.name 台北
```

## Notes

This app only displays the official websites in a WebKit view. You need your own subscriptions. UI text is in Traditional Chinese.

## License

MIT
