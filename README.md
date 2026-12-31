# TV Box（影音盒）

Turn an old Mac plugged into a TV into a lightweight streaming box with an Apple TV–style home screen. One native Swift file, no Xcode project, runs on Intel and Apple Silicon (macOS 13+). Built to give a 2013 MacBook Pro a second life.

把接電視的舊 Mac 變成看片機：Apple TV 風格首頁、一次只開一個網站、回首頁就釋放記憶體，手機當遙控器。單一 Swift 檔，不用 Xcode 專案，Intel 和 Apple 晶片都能跑（macOS 13 以上）。

## Screenshots

<p>
<img src="screenshots/home.jpg" width="68%" alt="Home screen">
<img src="screenshots/remote.jpg" width="28%" alt="Phone remote">
</p>

Home screen (backdrop and site icons are your own images, see below) and the phone remote.

<img src="docs/airplay.jpg" width="68%" alt="AirPlay now playing">

AirPlay now playing (optional). The song, artist and cover are made up. 圖中的歌曲和封面是假資料。

## Features

- tvOS-style home: large backdrop, frosted dock, "continue watching" row with snapshots
- One site at a time; going home destroys the web view to free memory (memory guard reloads if a page grows too big, but never while playing)
- Arrow-key navigation on regular websites (white focus ring, Enter to click), per-site zoom for couch viewing
- **Phone remote**: built-in web server on port 8800 with a 4-digit PIN (five different wrong PINs in 10 minutes locks that device out for 10 minutes); works over Tailscale when you're away from home Wi-Fi
- Search straight into the current site (Netflix, YouTube, Spotify, Apple Music, StreetVoice)
- YouTube opens in its TV layout
- **AirPlay now playing** (optional): cover and title fill the home screen while you AirPlay music to this Mac
- Mouse pointer hides after 20 seconds without movement
- Sleep mode: dims the external display via gamma
- Auto-moves to the TV when it's connected, prevents sleep while playing, launch at login
- Add your own sites; weather widget (Open-Meteo, no account)
- `/now` (local and Tailscale only): current site, title and playback position as JSON, plus the list of sites
- `/k?k=open:YouTube&p=<PIN>` opens a site by name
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

## AirPlay now playing

Off by default. The AirPlay receiver itself is [Shairport Sync](https://github.com/mikebrady/shairport-sync), which you install and run separately. TV Box only shows what it is playing.

AirPlay 接收是 Shairport Sync 做的，要另外安裝。影音盒只負責把正在播的歌顯示出來，預設關閉。

1. Build Shairport Sync with metadata support (`--with-metadata`) and turn it on in `shairport-sync.conf`:

   ```
   metadata = {
     enabled = "yes";
     include_cover_art = "yes";
     pipe_name = "/tmp/shairport-sync-metadata";
   };
   ```

2. Run the bridge (Python 3 standard library only, listens on this Mac only):

   ```sh
   python3 airplay/airplay_info.py --pipe /tmp/shairport-sync-metadata --port 8787
   ```

3. Tell TV Box where it is, then reopen the app:

   ```sh
   defaults write local.tvbox.app air.url http://127.0.0.1:8787
   defaults write local.tvbox.app air.name "Living Room"
   ```

Any key or a click dismisses the screen until the next song.

## Related

[SoloMini](https://github.com/Wei04827/solomini): turns a jailbroken iPad mini 2 into a desk console. Each project works without the other.

## Credits

- [Shairport Sync](https://github.com/mikebrady/shairport-sync) by Mike Brady, based on Shairport by James Laird. It does all the AirPlay work. None of its code is included here; `airplay/airplay_info.py` only reads its metadata pipe. See its repository for its licenses.
- Weather data from [Open-Meteo](https://open-meteo.com/).

## Notes

This app only displays the official websites in a WebKit view, and is not affiliated with Apple, YouTube or any of the services listed. The YouTube TV layout is requested by identifying as a TV browser, so YouTube may change or stop it at any time. You need your own subscriptions. UI text is in Traditional Chinese.

## License

MIT
