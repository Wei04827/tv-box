// 影音盒 (TV Box)：給舊 Mac 接電視用的輕量看片 App（Apple TV 風格首頁）
// 一次只開一個網站；回首頁就把網頁整個關掉釋放記憶體
// 編譯：zsh build.sh（同時包 Intel 和 Apple 晶片）
import AppKit
import CoreImage
import WebKit
import IOKit.pwr_mgt
import Network
import ServiceManagement

struct Site { let name: String; let sub: String; let url: String; let colors: [NSColor]; let tv: Bool; var snapshot: String? = nil; var title: String? = nil }
let BUILTIN: [Site] = [
    Site(name: "愛爾達", sub: "ELTA TV", url: "https://eltaott.tv/", colors: [NSColor(red: 0.04, green: 0.33, blue: 0.75, alpha: 1), NSColor(red: 0.02, green: 0.16, blue: 0.42, alpha: 1)], tv: false),
    Site(name: "NETFLIX", sub: "Netflix", url: "https://www.netflix.com/browse", colors: [NSColor(red: 0.08, green: 0.08, blue: 0.08, alpha: 1), NSColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1)], tv: false),
    Site(name: "YouTube", sub: "電視版", url: "https://www.youtube.com/tv", colors: [NSColor(red: 0.95, green: 0.10, blue: 0.10, alpha: 1), NSColor(red: 0.62, green: 0.02, blue: 0.02, alpha: 1)], tv: true),
    Site(name: "Spotify", sub: "網頁播放器", url: "https://open.spotify.com/", colors: [NSColor(red: 0.11, green: 0.73, blue: 0.33, alpha: 1), NSColor(red: 0.07, green: 0.09, blue: 0.08, alpha: 1)], tv: false),
    Site(name: "StreetVoice", sub: "街聲", url: "https://streetvoice.com/", colors: [NSColor(red: 1.0, green: 0.35, blue: 0.37, alpha: 1), NSColor(red: 0.62, green: 0.12, blue: 0.15, alpha: 1)], tv: false),
    Site(name: "Apple Music", sub: "網頁播放器", url: "https://music.apple.com/", colors: [NSColor(red: 0.98, green: 0.24, blue: 0.35, alpha: 1), NSColor(red: 0.55, green: 0.05, blue: 0.20, alpha: 1)], tv: false),
]
// 自己加的網站存在 UserDefaults
let PALETTE: [[NSColor]] = [[.systemPurple, NSColor(red: 0.25, green: 0.1, blue: 0.45, alpha: 1)], [.systemOrange, NSColor(red: 0.55, green: 0.25, blue: 0.0, alpha: 1)],
                            [.systemTeal, NSColor(red: 0.0, green: 0.3, blue: 0.35, alpha: 1)], [.systemPink, NSColor(red: 0.5, green: 0.1, blue: 0.25, alpha: 1)]]
func customSites() -> [Site] {
    let arr = UserDefaults.standard.array(forKey: "custom") as? [[String: String]] ?? []
    return arr.enumerated().map { i, d in Site(name: d["name"] ?? "網站", sub: URL(string: d["url"] ?? "")?.host ?? "", url: d["url"] ?? "", colors: PALETTE[i % PALETTE.count], tv: false) }
}
func allSites() -> [Site] { BUILTIN + customSites() }
// 繼續觀看：每個網站記一筆（最後看的網址、頁面標題、截圖）
func continueItems() -> [Site] {
    let arr = UserDefaults.standard.array(forKey: "continue") as? [[String: String]] ?? []
    return arr.compactMap { d in
        guard let base = allSites().first(where: { $0.name == d["site"] }), let u = d["url"] else { return nil }
        return Site(name: base.name, sub: base.sub, url: u, colors: base.colors, tv: base.tv, snapshot: d["snap"], title: d["title"])
    }
}
let SAFARI_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Safari/605.1.15"
// YouTube 電視版要電視的 UA 才會給大字、方向鍵操作的介面
// 2026-12-05 舊的 Tizen 6.0（Chrome 69）會被 YouTube 判成「不再完整支援」，改成 2024 年款三星電視（Tizen 8.0）
let TV_UA = "Mozilla/5.0 (SMART-TV; LINUX; Tizen 8.0) AppleWebKit/537.36 (KHTML, like Gecko) 108.0.5359.1/8.0 TV Safari/537.36"

// YouTube 電視版：藏掉「這部裝置不再完整支援 YouTube」提示（只是提醒條，不影響播放）
let HIDE_YT_DEPRECATION_JS = """
(function () {
  const KEY = ['不再完整支援', '不再支援 YouTube', 'no longer fully supports', 'no longer supports YouTube'];
  function sweep() {
    const walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT);
    let n; while ((n = walker.nextNode())) {
      const t = n.nodeValue || ''; if (!KEY.some(k => t.indexOf(k) >= 0)) continue;
      // 往上找到包住整條提示的框：字數不多（只有提示本身）的最外層
      let el = n.parentElement, box = el;
      while (el && el.parentElement && (el.parentElement.innerText || '').length < 120) { el = el.parentElement; box = el; }
      if (box && box.style.display !== 'none') box.style.display = 'none';
    }
  }
  new MutationObserver(sweep).observe(document.documentElement, { childList: true, subtree: true, characterData: true });
  setInterval(sweep, 2000); sweep();
})();
"""

// 「像電視版」：方向鍵在網頁按鈕間跳、白框焦點、Enter 點擊；隱藏雜訊
// Netflix 播放診斷：記錄錯誤、影片事件、版權保護（EME）支援，原生端定時讀 window.__tvdiag
let DIAG_JS = """
(function(){
  if (window.__tvdiag) return; const D = window.__tvdiag = [];
  const log = (k, m) => { try { D.push(new Date().toISOString().slice(11,19) + ' ' + k + ' ' + String(m).slice(0,300)); if (D.length > 300) D.splice(0, 100); } catch(e){} };
  window.addEventListener('error', e => log('error', (e.message||'') + ' @' + (e.filename||'').split('/').pop() + ':' + e.lineno), true);
  window.addEventListener('unhandledrejection', e => log('reject', e.reason && (e.reason.message || e.reason.name || e.reason)));
  const ce = console.error; console.error = function(...a){ log('console', a.map(x => { try { return typeof x === 'object' ? JSON.stringify(x) : x } catch(e){ return x } }).join(' ')); return ce.apply(this, a); };
  log('ua', navigator.userAgent);
  log('eme', 'WebKitMediaKeys=' + (typeof WebKitMediaKeys) + ' rmksa=' + (typeof navigator.requestMediaKeySystemAccess) + ' MSE=' + (typeof MediaSource) + ' ManagedMS=' + (typeof window.ManagedMediaSource));
  try { if (window.WebKitMediaKeys) log('eme', 'fps1_0 mp4=' + WebKitMediaKeys.isTypeSupported('com.apple.fps.1_0', 'video/mp4') + ' fps=' + WebKitMediaKeys.isTypeSupported('com.apple.fps', 'video/mp4')); } catch(e){ log('eme', 'legacy check err ' + e) }
  if (navigator.requestMediaKeySystemAccess) {
    navigator.requestMediaKeySystemAccess('com.apple.fps', [{initDataTypes:['sinf','skd'], videoCapabilities:[{contentType:'video/mp4; codecs="avc1.640028"'}], audioCapabilities:[{contentType:'audio/mp4; codecs="mp4a.40.2"'}]}])
      .then(a => log('eme', 'modern fps OK ' + a.keySystem)).catch(e => log('eme', 'modern fps FAIL ' + e.name + ' ' + e.message));
  }
  const _rmksa = navigator.requestMediaKeySystemAccess && navigator.requestMediaKeySystemAccess.bind(navigator);
  if (_rmksa) navigator.requestMediaKeySystemAccess = function(ks, cfg){ log('site-rmksa', ks); return _rmksa(ks, cfg).then(a => { log('site-rmksa', 'OK ' + ks); return a }, e => { log('site-rmksa', 'FAIL ' + ks + ' ' + e.name + ' ' + e.message); throw e }) };
  const hook = v => { if (v.__dg) return; v.__dg = 1;
    ['loadstart','loadedmetadata','canplay','playing','waiting','stalled','pause','encrypted','webkitneedkey','emptied','abort'].forEach(ev => v.addEventListener(ev, () => log('video', ev + ' t=' + v.currentTime.toFixed(1) + ' rs=' + v.readyState + ' ns=' + v.networkState)));
    v.addEventListener('error', () => log('video', 'ERROR code=' + (v.error && v.error.code) + ' ' + (v.error && v.error.message)));
    v.addEventListener('webkitkeyerror', e => log('video', 'keyerror ' + (e.target.webkitKeys && 'keys') ));
  };
  new MutationObserver(() => document.querySelectorAll('video').forEach(hook)).observe(document.documentElement, {childList:true, subtree:true});
  let last = ''; setInterval(() => { const t = document.querySelector('[data-uia*="error"], .nfp-fatal-error-view, .error-page, [class*="error-code"]'); const s = t ? t.innerText.slice(0,200) : ''; if (s && s !== last) { last = s; log('netflix-error', s) } }, 2000);
})();
"""
let TVNAV_JS = """
(function(){
  if (window.__tvnav) return; window.__tvnav = 1;
  const st = document.createElement('style');
  st.textContent = `.__tvf{outline:4px solid #fff!important;outline-offset:3px!important;border-radius:8px;box-shadow:0 0 0 8px rgba(255,255,255,.18)!important}
  .member-footer,.footer-divider,footer.site-footer{display:none!important}`;
  (document.head||document.documentElement).appendChild(st);
  const SEL = 'a[href],button,[role="button"],[role="link"],[role="option"],[role="tab"],input,[tabindex]:not([tabindex="-1"])';
  let cur = null;
  const vis = el => { const r = el.getBoundingClientRect(); if (r.width < 8 || r.height < 8) return false;
    const s = getComputedStyle(el); return s.visibility !== 'hidden' && s.display !== 'none' && r.bottom > 0 && r.top < innerHeight * 3; };
  function set(el){ if (cur) cur.classList.remove('__tvf'); cur = el; if (!el) return; el.classList.add('__tvf');
    try { el.focus({preventScroll:true}); } catch(e){} el.scrollIntoView({block:'nearest', inline:'nearest', behavior:'smooth'}); }
  function playing(){ const v = document.querySelector('video'); if (!v || v.paused) return false; const r = v.getBoundingClientRect(); return r.width > innerWidth * .6; }
  function move(dx, dy){
    const all = [...document.querySelectorAll(SEL)].filter(vis);
    if (!cur || !document.contains(cur)) { set(all.sort((a,b)=>{const ra=a.getBoundingClientRect(),rb=b.getBoundingClientRect();return (ra.top-rb.top)||(ra.left-rb.left)})[0]); return; }
    const c = cur.getBoundingClientRect(), cx = c.left + c.width/2, cy = c.top + c.height/2;
    let best = null, bs = 1e9;
    for (const el of all) { if (el === cur) continue;
      const r = el.getBoundingClientRect(), x = r.left + r.width/2, y = r.top + r.height/2, ddx = x - cx, ddy = y - cy;
      const main = dx ? ddx * dx : ddy * dy; if (main <= 4) continue;
      const side = dx ? Math.abs(ddy) : Math.abs(ddx); const score = main + side * 2.5;
      if (score < bs) { bs = score; best = el; } }
    if (best) set(best);
  }
  document.addEventListener('keydown', e => {
    const t = e.target; if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable) && !['ArrowUp','ArrowDown'].includes(e.key)) return;
    if (playing()) return;                       // 正在全螢幕播影片：方向鍵交給網站（快轉、音量）
    const m = {ArrowLeft:[-1,0], ArrowRight:[1,0], ArrowUp:[0,-1], ArrowDown:[0,1]}[e.key];
    if (m) { e.preventDefault(); e.stopPropagation(); move(...m); return; }
    if (e.key === 'Enter' && cur && document.contains(cur)) { e.preventDefault(); e.stopPropagation(); cur.click(); }
  }, true);
})();
"""
// 每個網站預設放大倍率（從沙發看），⌘＋／⌘－ 調整後會記住
let ZOOM_DEFAULT: [String: Double] = ["愛爾達": 1.3, "NETFLIX": 1.4, "Spotify": 1.5, "Apple Music": 1.5, "StreetVoice": 1.5]

// 網站圖示：內建的放在 App 的 Resources/icons；自己加的網站會抓網站圖示存在 Application Support
let ICON_KEY: [String: String] = ["愛爾達": "elta", "NETFLIX": "netflix", "YouTube": "youtube", "Spotify": "spotify", "Apple Music": "applemusic", "StreetVoice": "streetvoice"]
let SUPPORT = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("影音盒")
enum IconKind { case tile, square, store }
/// 找圖示：<名字>_tile.png（整塊卡片，自己做的）> <名字>.png（方形圖示，自己做的）> <名字>_1024（App Store 的，要裁邊）
func iconImage(_ s: Site) -> (NSImage, IconKind)? {
    if let k = ICON_KEY[s.name], let dir = Bundle.main.resourceURL?.appendingPathComponent("icons") {
        for (f, kind) in [("\(k)_tile.png", IconKind.tile), ("\(k)_tile.jpg", .tile), ("\(k).png", .square), ("\(k).jpg", .square), ("\(k)_1024.jpg", .store), ("\(k)_1024.png", .store)] {
            if let img = NSImage(contentsOf: dir.appendingPathComponent(f)) { return (img, kind) }
        }
    }
    if let h = URL(string: s.url)?.host, let img = NSImage(contentsOf: SUPPORT.appendingPathComponent(h + ".png")) { return (img, .square) }
    return nil
}
// 圖示左側中間的顏色，拿來當整塊卡片的底色，讓圖示跟背景連成一片
func edgeColor(_ img: NSImage) -> NSColor {
    guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .darkGray }
    let rep = NSBitmapImageRep(cgImage: cg), W = Double(rep.pixelsWide), H = Double(rep.pixelsHigh)
    // 從圖示內側找第一個不透明的點（Apple Music 那種四角透明的圖示要往內找）
    for (fx, fy) in [(0.13, 0.13), (0.13, 0.5), (0.5, 0.13), (0.5, 0.5)] {
        if let c = rep.colorAt(x: Int(W * fx), y: Int(H * fy)), c.alphaComponent > 0.9 { return c }
    }
    return .darkGray
}

// tvOS 那種「整塊就是 App」的卡片：直接畫出來，不再把方形圖示塞在中間
func drawnTile(_ s: Site, size: NSSize) -> NSImage? {
    let W = size.width, H = size.height
    func img(_ body: () -> Void) -> NSImage { let i = NSImage(size: size); i.lockFocus(); body(); i.unlockFocus(); return i }
    func text(_ t: String, _ font: NSFont, _ c: NSColor, center: NSPoint) {
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: c]; let sz = (t as NSString).size(withAttributes: a)
        (t as NSString).draw(at: NSPoint(x: center.x - sz.width / 2, y: center.y - sz.height / 2), withAttributes: a)
    }
    switch s.name {
    case "愛爾達":
        return img {
            NSGradient(colors: [NSColor(red: 1.0, green: 0.55, blue: 0.15, alpha: 1), NSColor(red: 0.93, green: 0.40, blue: 0.08, alpha: 1)])!.draw(in: NSRect(origin: .zero, size: size), angle: -90)
            let r = H * 0.26, c = NSPoint(x: W * 0.5, y: H * 0.6)
            let ring = NSBezierPath(); ring.appendArc(withCenter: c, radius: r, startAngle: -50, endAngle: 230); ring.lineWidth = H * 0.035
            NSColor.white.setStroke(); ring.stroke()
            let tri = NSBezierPath(); tri.move(to: NSPoint(x: c.x - r * 0.35, y: c.y + r * 0.5)); tri.line(to: NSPoint(x: c.x - r * 0.35, y: c.y - r * 0.5)); tri.line(to: NSPoint(x: c.x + r * 0.55, y: c.y)); tri.close()
            NSColor.white.setFill(); tri.fill()
            text("ELTA", .systemFont(ofSize: H * 0.2, weight: .black), .white, center: NSPoint(x: W * 0.5, y: H * 0.2))
        }
    case "YouTube":
        return img {
            NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
            let bw = H * 0.62, bh = H * 0.44
            let b = NSBezierPath(roundedRect: NSRect(x: (W - bw) / 2, y: (H - bh) / 2, width: bw, height: bh), xRadius: bh * 0.28, yRadius: bh * 0.28)
            NSColor(red: 1, green: 0, blue: 0.0, alpha: 1).setFill(); b.fill()
            let t = NSBezierPath(); let cx = W / 2 + bh * 0.06, cy = H / 2
            t.move(to: NSPoint(x: cx - bh * 0.18, y: cy + bh * 0.22)); t.line(to: NSPoint(x: cx - bh * 0.18, y: cy - bh * 0.22)); t.line(to: NSPoint(x: cx + bh * 0.24, y: cy)); t.close()
            NSColor.white.setFill(); t.fill()
        }
    case "Apple Music":
        return img {
            NSGradient(colors: [NSColor(red: 0.99, green: 0.36, blue: 0.43, alpha: 1), NSColor(red: 0.98, green: 0.18, blue: 0.29, alpha: 1)])!.draw(in: NSRect(origin: .zero, size: size), angle: -90)
            if let note = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: H * 0.5, weight: .semibold)) {
                let t = NSImage(size: note.size); t.lockFocus(); NSColor.white.set(); NSRect(origin: .zero, size: note.size).fill(); note.draw(at: .zero, from: .zero, operation: .destinationIn, fraction: 1); t.unlockFocus()
                t.draw(at: NSPoint(x: (W - t.size.width) / 2, y: (H - t.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
            }
        }
    case "StreetVoice":
        // 整塊填官方紅（App Store 圖示取樣 #FF595F），上面放去背的白色 SV，不會有方塊色差
        guard let logo = Bundle.main.resourceURL.flatMap({ NSImage(contentsOf: $0.appendingPathComponent("icons/streetvoice_logo.png")) }) else { return nil }
        return img {
            NSColor(srgbRed: 1, green: 89 / 255, blue: 95 / 255, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
            let h = H * 0.95
            logo.draw(in: NSRect(x: (W - h) / 2, y: (H - h) / 2, width: h, height: h), from: .zero, operation: .sourceOver, fraction: 1)
        }
    case "NETFLIX", "Spotify":
        // 圖示底色是整片純色：卡片用同一色，圖示整張放中間（裁掉 App Store 自帶的圓角邊）
        guard let (icon, _) = iconImage(s), let cg = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return img {
            let rep = NSBitmapImageRep(cgImage: cg)
            (rep.colorAt(x: Int(Double(cg.width) * 0.03), y: cg.height / 2) ?? .black).usingColorSpace(.sRGB)?.setFill(); NSRect(origin: .zero, size: size).fill()
            let h = H * (s.name == "Spotify" ? 0.72 : 1.0)
            icon.draw(in: NSRect(x: (W - h) / 2, y: (H - h) / 2, width: h, height: h), from: NSRect(x: icon.size.width * 0.08, y: icon.size.height * 0.08, width: icon.size.width * 0.84, height: icon.size.height * 0.84), operation: .sourceOver, fraction: 1)
        }
    default: return nil
    }
}

func cleanTitle(_ t: String) -> String {
    var x = t
    for suf in [" - YouTube", " | Netflix", " - Netflix", " | Spotify", " - Apple Music", " — Apple Music",  " | 愛爾達電視", " | StreetVoice 街聲", " - StreetVoice 街聲"] { if x.hasSuffix(suf) { x = String(x.dropLast(suf.count)) } }
    return x.isEmpty ? t : x
}

final class Tile: NSView {
    let site: Site; var onPick: (() -> Void)?; var onRemove: (() -> Void)?
    var focused = false { didSet { animate() } }
    private let card = CALayer(), art = CALayer(), shine = CAGradientLayer(), title = CATextLayer(), sub = CATextLayer()
    let label = NSTextField(labelWithString: "")
    private var hasIcon = false, fullBleed = false
    init(_ s: Site) {
        site = s; super.init(frame: .zero); wantsLayer = true; layer!.masksToBounds = false
        layer!.shadowColor = NSColor.black.cgColor; layer!.shadowOpacity = 0.45; layer!.shadowRadius = 16; layer!.shadowOffset = CGSize(width: 0, height: -10)
        card.cornerRadius = 18; card.masksToBounds = true; layer!.addSublayer(card)
        if let snap = s.snapshot, let im = NSImage(contentsOfFile: snap) {
            hasIcon = true; fullBleed = true
            art.contents = im; art.contentsGravity = .resizeAspectFill; card.addSublayer(art)
            let g = CAGradientLayer(); g.name = "cg"
            g.colors = [NSColor(white: 0, alpha: 0.85).cgColor, NSColor(white: 0, alpha: 0).cgColor]; g.startPoint = CGPoint(x: 0.5, y: 0); g.endPoint = CGPoint(x: 0.5, y: 0.6)
            card.addSublayer(g)
            let tt = CATextLayer(); tt.name = "ct"; tt.contentsScale = 2; tt.truncationMode = .end; tt.isWrapped = false
            tt.string = NSAttributedString(string: cleanTitle(s.title ?? s.name), attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.white])
            card.addSublayer(tt)
            let badge = CATextLayer(); badge.name = "cb"; badge.contentsScale = 2
            badge.string = NSAttributedString(string: (s.name == "NETFLIX" ? "Netflix" : s.name).uppercased(), attributes: [.font: NSFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: NSColor(white: 1, alpha: 0.7), .kern: 1.2])
            card.addSublayer(badge)
        } else if let k = ICON_KEY[s.name], Bundle.main.resourceURL.map({ !FileManager.default.fileExists(atPath: $0.appendingPathComponent("icons/\(k)_tile.png").path) }) ?? true,
           let d = drawnTile(s, size: NSSize(width: 1000, height: 600)) {
            hasIcon = true; fullBleed = true
            art.contents = d; art.contentsGravity = .resizeAspectFill; card.addSublayer(art)
        } else if let (img, kind) = iconImage(s) {
            hasIcon = true; fullBleed = kind == .tile
            card.backgroundColor = edgeColor(img).cgColor
            art.contents = img; art.contentsGravity = fullBleed ? .resizeAspectFill : .resizeAspect
            // App Store 的圖示自帶圓角邊：只取中間 80%；自己做的圖照原樣
            if kind == .store { art.contentsRect = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8) }
            card.addSublayer(art)
        } else {
            let g = CAGradientLayer(); g.colors = s.colors.map { $0.cgColor }; g.startPoint = CGPoint(x: 0, y: 1); g.endPoint = CGPoint(x: 1, y: 0)
            card.addSublayer(g); g.name = "grad"
            for (t, txt, size, w) in [(title, s.name, s.name.count > 6 ? 25.0 : 40.0, NSFont.Weight.black), (sub, s.sub, 17.0, NSFont.Weight.medium)] {
                t.string = NSAttributedString(string: txt, attributes: [.font: NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: NSColor.white])
                t.alignmentMode = .center; t.contentsScale = 2; card.addSublayer(t)
            }
        }
        // tvOS 那種斜斜的反光，選到時才出現
        shine.colors = [NSColor(white: 1, alpha: 0.0).cgColor, NSColor(white: 1, alpha: 0.22).cgColor, NSColor(white: 1, alpha: 0.0).cgColor]
        shine.startPoint = CGPoint(x: 0, y: 1); shine.endPoint = CGPoint(x: 1, y: 0); shine.opacity = 0; card.addSublayer(shine)
        label.stringValue = s.snapshot != nil ? "繼續觀看" : (s.name == "NETFLIX" ? "Netflix" : (s.name == "＋" ? "加網站" : s.name)); label.font = .systemFont(ofSize: 20, weight: .semibold)
        label.textColor = .white; label.alignment = .center; label.alphaValue = 0
        let tr = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self); addTrackingArea(tr)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); if let sv = superview, label.superview !== sv { sv.addSubview(label) } }
    override func removeFromSuperview() { label.removeFromSuperview(); super.removeFromSuperview() }
    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        card.frame = bounds; shine.frame = bounds
        if hasIcon { if fullBleed { art.frame = bounds } else { let h = bounds.height * 0.78; art.frame = CGRect(x: (bounds.width - h) / 2, y: (bounds.height - h) / 2, width: h, height: h) } }
        card.sublayers?.first { $0.name == "grad" }?.frame = bounds
        card.sublayers?.first { $0.name == "cg" }?.frame = bounds
        card.sublayers?.first { $0.name == "ct" }?.frame = CGRect(x: 14, y: 12, width: bounds.width - 28, height: 20)
        card.sublayers?.first { $0.name == "cb" }?.frame = CGRect(x: 14, y: 32, width: bounds.width - 28, height: 14)
        title.frame = CGRect(x: 0, y: bounds.midY - 10, width: bounds.width, height: 52)
        sub.frame = CGRect(x: 0, y: bounds.midY - 40, width: bounds.width, height: 24)
        layer!.anchorPoint = CGPoint(x: 0.5, y: 0.5); layer!.position = CGPoint(x: frame.midX, y: frame.midY)
        CATransaction.commit()
        label.frame = NSRect(x: frame.minX, y: frame.minY - 44, width: frame.width, height: 26)
    }
    private func animate() {
        CATransaction.begin(); CATransaction.setAnimationDuration(0.2)
        layer!.transform = focused ? CATransform3DMakeScale(1.12, 1.12, 1) : CATransform3DIdentity
        layer!.shadowOpacity = focused ? 0.8 : 0.35; layer!.shadowRadius = focused ? 34 : 14
        shine.opacity = focused ? 1 : 0
        CATransaction.commit()
        label.alphaValue = 0   // 卡片下面的小字不顯示
    }
    override func mouseEntered(with e: NSEvent) { var v = superview; while v != nil && !(v is Home) { v = v?.superview }; (v as? Home)?.focus(self) }
    override func mouseUp(with e: NSEvent) { onPick?() }
    override func rightMouseUp(with e: NSEvent) {
        guard onRemove != nil else { return }
        let m = NSMenu(); m.addItem(withTitle: "從首頁移除「\(site.name)」", action: #selector(rm), keyEquivalent: "").target = self
        NSMenu.popUpContextMenu(m, with: e, for: self)
    }
    @objc func rm() { onRemove?() }
}

// ---------- 小工具（像 HomeView／iPhone 小工具：毛玻璃圓角卡片）----------
final class Widget: NSVisualEffectView {
    let icon = NSImageView(), title = NSTextField(labelWithString: ""), line1 = NSTextField(labelWithString: ""), line2 = NSTextField(labelWithString: "")
    init(width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 96))
        material = .hudWindow; blendingMode = .withinWindow; state = .active; wantsLayer = true; layer?.cornerRadius = 22; layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true; heightAnchor.constraint(equalToConstant: 96).isActive = true
        title.font = .systemFont(ofSize: 12, weight: .semibold); title.textColor = NSColor(white: 1, alpha: 0.6)
        line1.font = .systemFont(ofSize: 24, weight: .semibold); line1.textColor = .white; line1.lineBreakMode = .byTruncatingTail
        line2.font = .systemFont(ofSize: 13, weight: .medium); line2.textColor = NSColor(white: 1, alpha: 0.75); line2.lineBreakMode = .byTruncatingTail
        icon.symbolConfiguration = .init(pointSize: 20, weight: .semibold); icon.contentTintColor = .white
        for v in [icon, title, line1, line2] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), icon.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6), title.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            line1.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), line1.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            line1.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 4),
            line2.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), line2.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            line2.topAnchor.constraint(equalTo: line1.bottomAnchor, constant: 1)])
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(symbol: String, color: NSColor = .white, title t: String, _ a: String, _ b: String) {
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil); icon.contentTintColor = color
        title.stringValue = t; line1.stringValue = a; line2.stringValue = b
    }
}
// 天氣代碼（Open-Meteo）→ SF Symbol、中文
func weatherInfo(_ code: Int, night: Bool) -> (String, String, NSColor) {
    switch code {
    case 0: return (night ? "moon.stars.fill" : "sun.max.fill", "晴", night ? .white : .systemYellow)
    case 1, 2: return (night ? "cloud.moon.fill" : "cloud.sun.fill", "晴時多雲", .white)
    case 3: return ("cloud.fill", "陰", .white)
    case 45, 48: return ("cloud.fog.fill", "霧", .white)
    case 51...57: return ("cloud.drizzle.fill", "毛毛雨", .systemCyan)
    case 61...67, 80...82: return ("cloud.rain.fill", "雨", .systemCyan)
    case 95...99: return ("cloud.bolt.rain.fill", "雷雨", .systemYellow)
    default: return ("cloud.fill", "多雲", .white)
    }
}

// ---------- 首頁（tvOS 風格）：上面滿版大圖，下面一條毛玻璃 Dock，第二排在下面露一點 ----------
let DOCK_COUNT = BUILTIN.count   // 內建的網站全部放在 Dock（加了 StreetVoice 後是 7 個）
func heroImage(_ s: Site, size: NSSize) -> NSImage {
    // 有自己放的大圖（icons/<名字>_hero.jpg）就用；沒有就用圖示顏色＋放大模糊的圖示做一張
    if let k = ICON_KEY[s.name], let dir = Bundle.main.resourceURL?.appendingPathComponent("icons") {
        for f in ["\(k)_hero.jpg", "\(k)_hero.png"] { if let img = NSImage(contentsOf: dir.appendingPathComponent(f)) { return img } }
    }
    let img = NSImage(size: size)
    img.lockFocus()
    let icon = iconImage(s)?.0
    let base = icon.map { edgeColor($0) } ?? (s.colors.first ?? .darkGray)
    NSGradient(colors: [base.blended(withFraction: 0.35, of: .black)!, base.blended(withFraction: 0.82, of: .black)!])!.draw(in: NSRect(origin: .zero, size: size), angle: -70)
    if let icon = icon, let tiff = icon.tiffRepresentation, let ci = CIImage(data: tiff) {
        let blur = ci.clampedToExtent().applyingGaussianBlur(sigma: 40).cropped(to: ci.extent)
        let rep = NSCIImageRep(ciImage: blur); let big = NSImage(size: rep.size); big.addRepresentation(rep)
        let h = size.height * 1.3
        big.draw(in: NSRect(x: size.width * 0.38, y: -size.height * 0.15, width: h, height: h), from: .zero, operation: .sourceOver, fraction: 0.6)
    }
    // 左邊往底色淡出，沒有硬邊
    NSGradient(colors: [base.blended(withFraction: 0.75, of: .black)!, base.blended(withFraction: 0.75, of: .black)!.withAlphaComponent(0)])!
        .draw(in: NSRect(x: 0, y: 0, width: size.width * 0.62, height: size.height), angle: 0)
    // 底部加暗，讓 Dock 和字看得清楚
    NSGradient(colors: [NSColor(white: 0, alpha: 0.75), NSColor(white: 0, alpha: 0)])!.draw(in: NSRect(x: 0, y: 0, width: size.width, height: size.height * 0.55), angle: 90)
    img.unlockFocus(); return img
}

final class Home: NSView {
    var tiles: [Tile] = []; var idx = 0; var onPick: ((Site) -> Void)?; var onAdd: (() -> Void)?
    var pin = "" { didSet { info.stringValue = pin.isEmpty ? "" : "手機遙控  \(Remote.url())" + (Remote.tsURL().map { "　外出 \($0)" } ?? "") + "   密碼 \(pin)" } }
    private let hero = NSView(), heroB = NSView(), shade = NSView(), titleL = NSTextField(labelWithString: ""), subL = NSTextField(labelWithString: "")
    private let pill = NSVisualEffectView(), clock = NSTextField(labelWithString: ""), info = NSTextField(labelWithString: "")
    private let dock = NSVisualEffectView(), content = NSView(), rowTitle = NSTextField(labelWithString: "")
    let widgets = NSStackView()
    private var row2Shift: CGFloat = 0, heroCache: [String: NSImage] = [:]
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; layer?.backgroundColor = NSColor.black.cgColor
        for h in [hero, heroB] { h.wantsLayer = true; h.layer?.contentsGravity = .resizeAspectFill; h.layer?.masksToBounds = true; addSubview(h) }
        heroB.alphaValue = 0
        // 暗角：底部（Dock 那邊）和左上（標題那邊）壓暗，圖本身保持亮
        shade.wantsLayer = true
        let g1 = CAGradientLayer(); g1.colors = [NSColor(white: 0, alpha: 0.85).cgColor, NSColor(white: 0, alpha: 0.0).cgColor]; g1.startPoint = CGPoint(x: 0.5, y: 0); g1.endPoint = CGPoint(x: 0.5, y: 0.6); g1.name = "b"
        let g2 = CAGradientLayer(); g2.colors = [NSColor(white: 0, alpha: 0.55).cgColor, NSColor(white: 0, alpha: 0.0).cgColor]; g2.startPoint = CGPoint(x: 0, y: 1); g2.endPoint = CGPoint(x: 0.55, y: 0.55); g2.name = "t"
        shade.layer?.addSublayer(g1); shade.layer?.addSublayer(g2); addSubview(shade)
        addSubview(content)
        titleL.font = .systemFont(ofSize: 64, weight: .heavy); titleL.textColor = .white
        subL.font = .systemFont(ofSize: 22, weight: .medium); subL.textColor = NSColor(white: 1, alpha: 0.8)
        for l in [titleL, subL] { l.wantsLayer = true; l.shadow = { let s = NSShadow(); s.shadowBlurRadius = 12; s.shadowColor = NSColor(white: 0, alpha: 0.6); return s }(); addSubview(l) }
        // 小標平常藏起來，點大標才顯示／再點收起
        subL.alphaValue = 0
        titleL.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(titleClicked)))
        pill.material = .hudWindow; pill.blendingMode = .withinWindow; pill.state = .active; pill.wantsLayer = true; pill.layer?.cornerRadius = 18
        clock.font = .systemFont(ofSize: 20, weight: .semibold); clock.textColor = .white; pill.addSubview(clock); addSubview(pill)
        pill.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(clockClicked)))
        info.font = .systemFont(ofSize: 15, weight: .medium); info.textColor = NSColor(white: 1, alpha: 0.75); info.alphaValue = 0; addSubview(info)
        dock.material = .hudWindow; dock.blendingMode = .withinWindow; dock.state = .active; dock.wantsLayer = true; dock.layer?.cornerRadius = 30
        content.addSubview(dock)
        rowTitle.font = .systemFont(ofSize: 17, weight: .semibold); rowTitle.textColor = NSColor(white: 1, alpha: 0.6); content.addSubview(rowTitle)
        widgets.orientation = .horizontal; widgets.spacing = 14; widgets.alignment = .top; addSubview(widgets)
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }; tick()
        rebuild()
        for w in [weatherW, calW, nowW] { widgets.addArrangedSubview(w) }
        calW.isHidden = true; nowW.isHidden = true
        refreshWidgets()
        Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in self?.refreshWidgets() }
    }
    required init?(coder: NSCoder) { fatalError() }
    let weatherW = Widget(width: 190), calW = Widget(width: 250), nowW = Widget(width: 250)
    func refreshWidgets() {
        // 天氣：Open-Meteo（免費、不用帳號）。位置用 defaults write 設定：weather.lat / weather.lon / weather.name（預設台北）
        let ud = UserDefaults.standard
        let lat = ud.string(forKey: "weather.lat") ?? "25.04", lon = ud.string(forKey: "weather.lon") ?? "121.56", city = ud.string(forKey: "weather.name") ?? "台北"
        let u = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min&timezone=Asia%2FTaipei&forecast_days=1")!
        URLSession.shared.dataTask(with: u) { [weak self] d, _, _ in
            guard let d = d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let c = j["current"] as? [String: Any], let t = c["temperature_2m"] as? Double, let code = c["weather_code"] as? Int else { return }
            let day = j["daily"] as? [String: Any]
            let hi = (day?["temperature_2m_max"] as? [Double])?.first, lo = (day?["temperature_2m_min"] as? [Double])?.first
            let (sym, zh, col) = weatherInfo(code, night: (c["is_day"] as? Int) == 0)
            DispatchQueue.main.async {
                self?.weatherW.set(symbol: sym, color: col, title: city, "\(Int(t.rounded()))°", hi != nil ? "\(zh)　高 \(Int(hi!.rounded()))° 低 \(Int(lo!.rounded()))°" : zh)
                self?.needsLayout = true
            }
        }.resume()
        // 正在播放／上次看到
        if let c = continueItems().first {
            nowW.set(symbol: "play.circle.fill", color: .white, title: "上次看到 · " + (c.name == "NETFLIX" ? "Netflix" : c.name), cleanTitle(c.title ?? c.name), "按 ↓ 到「繼續觀看」")
            nowW.isHidden = false
        } else { nowW.isHidden = true }
        needsLayout = true
    }
    func rebuild() {
        tiles.forEach { $0.removeFromSuperview() }; tiles = []
        let customs = Set(customSites().map { $0.url })
        for s in BUILTIN + continueItems() + customSites() {
            let t = Tile(s); t.onPick = { [weak self] in self?.onPick?(s) }
            if customs.contains(s.url) && s.snapshot == nil { t.onRemove = { [weak self] in self?.remove(s) } }
            tiles.append(t)
        }
        rowTitle.stringValue = continueItems().isEmpty ? "" : "繼續觀看"
        let plus = Tile(Site(name: "＋", sub: "加網站", url: "", colors: [NSColor(white: 0.3, alpha: 1), NSColor(white: 0.16, alpha: 1)], tv: false))
        plus.onPick = { [weak self] in self?.onAdd?() }; tiles.append(plus)
        for t in tiles { content.addSubview(t) }
        idx = min(idx, tiles.count - 1); tiles[idx].focused = true; needsLayout = true; showHero(animated: false)
        if weatherW.superview != nil { refreshWidgets() }
    }
    func remove(_ s: Site) {
        var arr = UserDefaults.standard.array(forKey: "custom") as? [[String: String]] ?? []
        arr.removeAll { $0["url"] == s.url }; UserDefaults.standard.set(arr, forKey: "custom"); rebuild()
    }
    func tick() { let f = DateFormatter(); f.dateFormat = "HH:mm"; clock.stringValue = f.string(from: Date()); needsLayout = true }
    private var tileW: CGFloat = 0, tileH: CGFloat = 0, gap: CGFloat = 0
    override func layout() {
        super.layout()
        hero.frame = bounds; heroB.frame = bounds; shade.frame = bounds; shade.layer?.sublayers?.forEach { $0.frame = bounds }; content.frame = NSRect(x: 0, y: row2Shift, width: bounds.width, height: bounds.height)
        let n = CGFloat(min(DOCK_COUNT, tiles.count)); gap = bounds.width * 0.016
        let dockW = bounds.width * 0.88
        tileW = (dockW - gap * (n + 1)) / n; tileH = tileW * 0.6
        let dockH = tileH + gap * 2, dockY = bounds.height * 0.17
        dock.frame = NSRect(x: (bounds.width - dockW) / 2, y: dockY, width: dockW, height: dockH)
        for (i, t) in tiles.enumerated() {
            if i < DOCK_COUNT {
                t.frame = NSRect(x: dock.frame.minX + gap + CGFloat(i) * (tileW + gap), y: dockY + gap, width: tileW, height: tileH)
            } else {
                let j = i - DOCK_COUNT
                t.frame = NSRect(x: dock.frame.minX + gap + CGFloat(j) * (tileW + gap), y: dockY - gap * 2.6 - tileH, width: tileW, height: tileH)
            }
            t.needsLayout = true
        }
        rowTitle.sizeToFit(); rowTitle.frame.origin = NSPoint(x: dock.frame.minX + gap, y: dock.frame.minY - gap * 2.6 + 6)
        let ws = widgets.fittingSize
        widgets.frame = NSRect(x: bounds.width - ws.width - 34, y: bounds.height - 128 - ws.height, width: ws.width, height: ws.height)
        titleL.sizeToFit(); titleL.frame.origin = NSPoint(x: bounds.width * 0.06, y: bounds.height * 0.80)
        subL.sizeToFit(); subL.frame.origin = NSPoint(x: bounds.width * 0.06 + 4, y: titleL.frame.minY - 34)
        clock.sizeToFit()
        pill.frame = NSRect(x: bounds.width - clock.frame.width - 64 - 30, y: bounds.height - 76, width: clock.frame.width + 40, height: 38)
        pill.toolTip = "點一下顯示手機遙控網址"
        clock.frame.origin = NSPoint(x: 20, y: (38 - clock.frame.height) / 2)
        info.sizeToFit(); info.frame.origin = NSPoint(x: pill.frame.maxX - info.frame.width, y: pill.frame.minY - info.frame.height - 8)
    }
    func showHero(animated: Bool = true) {
        let t = tiles[idx], s = t.site
        let key = s.url.isEmpty ? "plus" : s.url
        let img = heroCache[key] ?? heroImage(s, size: NSSize(width: 1600, height: 1000)); heroCache[key] = img
        let display = ["NETFLIX": "Netflix", "愛爾達": "ELTA", "＋": "加一個網站"]
        titleL.stringValue = display[s.name] ?? s.name
        subL.stringValue = s.name == "＋" ? "把常看的網站放到首頁" : (s.sub.isEmpty ? (URL(string: s.url)?.host ?? "") : s.sub)
        needsLayout = true
        if !animated { hero.layer?.contents = img; kenBurns(hero); return }
        heroB.layer?.contents = img; heroB.alphaValue = 0; kenBurns(heroB)
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.5; heroB.animator().alphaValue = 1 }) { [weak self] in
            guard let self = self else { return }
            self.hero.layer?.contents = img; self.kenBurns(self.hero); self.heroB.alphaValue = 0
        }
    }
    // 背景慢慢推近（像 Apple TV 螢幕保護程式的緩慢運鏡）
    func kenBurns(_ v: NSView) {
        guard let l = v.layer else { return }
        l.removeAnimation(forKey: "kb")
        let a = CABasicAnimation(keyPath: "transform"); a.fromValue = CATransform3DIdentity
        a.toValue = CATransform3DMakeScale(1.08, 1.08, 1); a.duration = 24; a.fillMode = .forwards; a.isRemovedOnCompletion = false   // 只推一次就停：無限循環會讓舊 Mac 一直重畫、變熱
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        l.anchorPoint = CGPoint(x: 0.5, y: 0.5); l.position = CGPoint(x: v.frame.midX, y: v.frame.midY)
        l.add(a, forKey: "kb")
    }
    func focus(_ t: Tile) { if let i = tiles.firstIndex(where: { $0 === t }), i != idx { move(to: i) } }
    func move(to i: Int) {
        tiles[idx].focused = false; idx = max(0, min(i, tiles.count - 1)); tiles[idx].focused = true
        // 選到第二排時整個畫面往上推，像 tvOS 往下捲
        let target: CGFloat = idx >= DOCK_COUNT ? tileH + gap * 2.6 : 0
        if target != row2Shift {
            row2Shift = target
            NSAnimationContext.runAnimationGroup { $0.duration = 0.3; content.animator().frame.origin.y = target }
        }
        showHero()
    }
    func activate() { tiles[idx].onPick?() }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) {
        if let ch = e.charactersIgnoringModifiers, let n = Int(ch), n >= 1, n <= tiles.count - 1 { move(to: n - 1); activate(); return }
        switch e.keyCode {
        case 123: move(to: idx - 1)
        case 124: move(to: idx + 1)
        case 126: if idx >= DOCK_COUNT { move(to: idx - DOCK_COUNT) }
        case 125: if idx < DOCK_COUNT { move(to: min(idx + DOCK_COUNT, tiles.count - 1)) }
        case 36, 76, 49: activate()
        case 34: toggleInfo()   // i
        default: super.keyDown(with: e)
        }
    }
    @objc func clockClicked() { toggleInfo() }
    var subShown = false
    @objc func titleClicked() {
        subShown.toggle()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; subL.animator().alphaValue = subShown ? 1 : 0 }
    }
    func toggleInfo() { NSAnimationContext.runAnimationGroup { $0.duration = 0.2; info.animator().alphaValue = info.alphaValue > 0 ? 0 : 1 } }
}

// ---------- AirPlay 正在播放：手機 AirPlay 到這台時蓋在首頁上（選用，要設定 air.url）----------
// 資料來自 airplay/airplay_info.py（/api/air），它讀 shairport-sync 的歌曲資訊管道
// 畫面是靜態的（沒有進度條、沒有動畫），換歌時才重畫一次，省 CPU
final class AirView: NSView {
    private let bg = NSView(), shade = NSView(), cover = NSView(), coverImg = CALayer()
    private let srcL = NSTextField(labelWithString: "")
    private let titleL = NSTextField(labelWithString: ""), artistL = NSTextField(labelWithString: "")
    private let pills = NSStackView(), airPill = NSVisualEffectView(), clockPill = NSVisualEffectView()
    private let airL = NSTextField(labelWithString: "AirPlay"), clockL = NSTextField(labelWithString: "")
    var onDismiss: (() -> Void)?
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true; layer?.backgroundColor = NSColor.black.cgColor
        bg.wantsLayer = true; bg.layer?.contentsGravity = .resizeAspectFill; bg.layer?.masksToBounds = true; addSubview(bg)
        shade.wantsLayer = true
        let g = CAGradientLayer()
        g.colors = [NSColor(white: 0, alpha: 0.65).cgColor, NSColor(white: 0, alpha: 0.25).cgColor, NSColor(white: 0, alpha: 0.1).cgColor]
        g.locations = [0, 0.55, 1]; g.startPoint = CGPoint(x: 0, y: 0.5); g.endPoint = CGPoint(x: 1, y: 0.5)
        shade.layer?.addSublayer(g); addSubview(shade)
        // 外層負責陰影、內層負責圓角（同一層做圓角會把陰影切掉）
        cover.wantsLayer = true
        coverImg.contentsGravity = .resizeAspectFill; coverImg.cornerRadius = 14; coverImg.masksToBounds = true
        cover.layer?.addSublayer(coverImg)
        cover.shadow = { let s = NSShadow(); s.shadowBlurRadius = 40; s.shadowOffset = NSSize(width: 0, height: -20); s.shadowColor = NSColor(white: 0, alpha: 0.55); return s }()
        addSubview(cover)
        srcL.font = .systemFont(ofSize: 18, weight: .semibold); srcL.textColor = NSColor(white: 1, alpha: 0.7)
        titleL.font = .systemFont(ofSize: 52, weight: .bold); titleL.textColor = .white
        artistL.font = .systemFont(ofSize: 26, weight: .medium); artistL.textColor = NSColor(white: 1, alpha: 0.75)
        for l in [titleL, artistL] { l.lineBreakMode = .byTruncatingTail; l.maximumNumberOfLines = 2; l.cell?.wraps = true; l.cell?.truncatesLastVisibleLine = true }
        for l in [srcL, titleL, artistL] { addSubview(l) }
        for (p, l) in [(airPill, airL), (clockPill, clockL)] {
            p.material = .hudWindow; p.blendingMode = .withinWindow; p.state = .active; p.wantsLayer = true; p.layer?.cornerRadius = 18
            l.font = .systemFont(ofSize: 19, weight: .semibold); l.textColor = .white; p.addSubview(l); pills.addArrangedSubview(p)
        }
        pills.orientation = .horizontal; pills.spacing = 10; addSubview(pills)
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(clicked)))
        tick()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func clicked() { onDismiss?() }
    func tick() { let f = DateFormatter(); f.dateFormat = "HH:mm"; clockL.stringValue = f.string(from: Date()); needsLayout = true }
    func show(title: String, artist: String, album: String, from: String, image: NSImage?) {
        srcL.stringValue = from.isEmpty ? "播放到 \(App.AIR_NAME)" : "從 \(from) 播放到 \(App.AIR_NAME)"
        titleL.stringValue = title
        artistL.stringValue = [artist, album].filter { !$0.isEmpty }.joined(separator: " — ")
        coverImg.contents = image
        coverImg.backgroundColor = NSColor(white: 0.2, alpha: 1).cgColor
        bg.layer?.contents = image.flatMap { AirView.blurred($0) }
        tick()
    }
    // 封面縮小後再模糊，當作背景顏色（只在換歌時算一次）
    static func blurred(_ img: NSImage) -> CGImage? {
        guard let t = img.tiffRepresentation, let ci = CIImage(data: t) else { return nil }
        let small = ci.transformed(by: CGAffineTransform(scaleX: 96 / max(ci.extent.width, 1), y: 96 / max(ci.extent.height, 1)))
        let out = small.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 18])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.1, kCIInputBrightnessKey: -0.22])
            .cropped(to: small.extent)
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(out, from: out.extent)
    }
    override func layout() {
        super.layout()
        let W = bounds.width, H = bounds.height, s = H / 720
        bg.frame = bounds.insetBy(dx: -60 * s, dy: -60 * s); shade.frame = bounds; shade.layer?.sublayers?.forEach { $0.frame = bounds }
        let c = 430 * s
        cover.frame = NSRect(x: W - 96 * s - c, y: H - 110 * s - c, width: c, height: c)
        CATransaction.begin(); CATransaction.setDisableActions(true); coverImg.frame = cover.bounds; coverImg.cornerRadius = 14 * s; CATransaction.commit()
        titleL.font = .systemFont(ofSize: 52 * s, weight: .bold); artistL.font = .systemFont(ofSize: 26 * s, weight: .medium); srcL.font = .systemFont(ofSize: 18 * s, weight: .semibold)
        let x = 84 * s, w = max(cover.frame.minX - x - 60 * s, 200)
        artistL.preferredMaxLayoutWidth = w; titleL.preferredMaxLayoutWidth = w
        let ah = artistL.sizeThatFits(NSSize(width: w, height: 400)).height
        let th = titleL.sizeThatFits(NSSize(width: w, height: 400)).height
        artistL.frame = NSRect(x: x, y: 150 * s, width: w, height: ah)
        titleL.frame = NSRect(x: x, y: artistL.frame.maxY + 8 * s, width: w, height: th)
        srcL.sizeToFit(); srcL.frame.origin = NSPoint(x: x, y: titleL.frame.maxY + 14 * s)
        for (p, l) in [(airPill, airL), (clockPill, clockL)] {
            l.sizeToFit(); let pw = l.frame.width + 36, ph: CGFloat = 38
            p.frame.size = NSSize(width: pw, height: ph); l.frame.origin = NSPoint(x: 18, y: (ph - l.frame.height) / 2)
            p.removeConstraints(p.constraints); p.widthAnchor.constraint(equalToConstant: pw).isActive = true; p.heightAnchor.constraint(equalToConstant: ph).isActive = true
        }
        let fs = pills.fittingSize
        pills.frame = NSRect(x: W - 44 * s - fs.width, y: H - 34 * s - fs.height, width: fs.width, height: fs.height)
    }
}

// ---------- 手機遙控器：同一個 Wi-Fi，手機開網址就能操作（要密碼）----------
final class Remote {
    static let port: UInt16 = 8800
    static var diag: (() -> String)?
    static var now: (() -> String)?   // 其他程式查「現在在看什麼」：/now（只限本機與 Tailscale）
    var listener: NWListener?; let pin: String; let handle: (String) -> Void
    // 猜密碼限制：同一台裝置 10 分鐘內試錯 5 組不同的密碼，就擋 10 分鐘（手機一直送同一組舊密碼只算一次）
    var wrong: [String: [String: Date]] = [:], blocked: [String: Date] = [:]
    func check(_ p: String, _ peer: String) -> String? {
        if peer.hasPrefix("127.") { return p == pin ? nil : "badpin" }   // 這台自己不擋
        let who = peer.contains(":") ? "v6" : String(peer.split(separator: "%").first ?? "?"), now = Date()
        if let t = blocked[who] { if now < t { return "錯太多次，10 分鐘後再試" }; blocked[who] = nil; wrong[who] = nil }
        if p == pin { wrong[who] = nil; return nil }
        if p.isEmpty { return "badpin" }
        var w = (wrong[who] ?? [:]).filter { now.timeIntervalSince($0.value) < 600 }
        w[p] = now; wrong[who] = w
        if w.count >= 5 { blocked[who] = now.addingTimeInterval(600) }
        return "badpin"
    }
    init(pin: String, handle: @escaping (String) -> Void) { self.pin = pin; self.handle = handle }
    // Tailscale 位址（100.64–127.x.x）：不在同一個 Wi-Fi 也能遙控
    static func tsURL() -> String? {
        var out: String? = nil
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return nil }
        var p = ifaddr
        while let a = p {
            let f = a.pointee
            if f.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                var h = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(f.ifa_addr, socklen_t(f.ifa_addr.pointee.sa_len), &h, socklen_t(h.count), nil, 0, NI_NUMERICHOST)
                let ip = String(cString: h), parts = ip.split(separator: ".").compactMap { Int($0) }
                if parts.count == 4, parts[0] == 100, (64...127).contains(parts[1]) { out = "http://\(ip):\(port)"; break }
            }
            p = f.ifa_next
        }
        freeifaddrs(ifaddr); return out
    }
    static func url() -> String {
        var ip = "這台電腦的 IP"
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0 {
            var p = ifaddr
            while let a = p {
                let f = a.pointee
                if f.ifa_addr.pointee.sa_family == UInt8(AF_INET), let n = String(validatingUTF8: f.ifa_name), n.hasPrefix("en") {
                    var h = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(f.ifa_addr, socklen_t(f.ifa_addr.pointee.sa_len), &h, socklen_t(h.count), nil, 0, NI_NUMERICHOST)
                    ip = String(cString: h); break
                }
                p = f.ifa_next
            }
            freeifaddrs(ifaddr)
        }
        return "http://\(ip):\(port)"
    }
    func start() {
        listener = try? NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: Remote.port)!)
        listener?.newConnectionHandler = { [weak self] c in self?.serve(c) }
        listener?.start(queue: .main)
    }
    func serve(_ c: NWConnection) {
        c.start(queue: .main)
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] d, _, _, _ in
            guard let self = self, let d = d, let req = String(data: d, encoding: .utf8) else { c.cancel(); return }
            let line = req.components(separatedBy: "\r\n").first ?? ""
            let path = line.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            var body = REMOTE_HTML, type = "text/html; charset=utf-8"
            var peer = ""
            if case let .hostPort(host, _) = c.endpoint { peer = "\(host)" }
            let pp = peer.split(separator: ".").compactMap { Int($0) }
            let tsPeer = pp.count == 4 && pp[0] == 100 && (64...127).contains(pp[1])
            if path.hasPrefix("/apple-touch-icon"), let u = Bundle.main.resourceURL?.appendingPathComponent("touch.png"), let png = try? Data(contentsOf: u) {   // iPhone 主畫面圖示
                let head = "HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: \(png.count)\r\nCache-Control: max-age=86400\r\nConnection: close\r\n\r\n"
                c.send(content: Data(head.utf8) + png, completion: .contentProcessed { _ in c.cancel() }); return
            }
            if path.hasPrefix("/sys") {   // 遠端看系統占用（只限 Tailscale／本機）
                guard tsPeer || peer.hasPrefix("127.") else { c.cancel(); return }
                DispatchQueue.global().async {
                    let sh = "date; uptime; echo; memory_pressure | tail -1; sysctl -n hw.memsize | awk '{print \"RAM \" $1/1073741824 \" GB\"}'; vm_stat | head -12; sysctl vm.swapusage; echo; df -h / | tail -1; echo; echo '== CPU 前 15 =='; ps -Aceo pcpu,pmem,rss,comm -r | head -16; echo; echo '== 記憶體前 15 =='; ps -Aceo rss,pmem,pcpu,comm -m | head -16; echo; pmset -g therm 2>/dev/null; pmset -g batt 2>/dev/null"
                    let p = Process(); p.launchPath = "/bin/sh"; p.arguments = ["-c", sh]
                    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
                    try? p.run(); let out = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
                    let head = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(out.count)\r\nConnection: close\r\n\r\n"
                    c.send(content: Data(head.utf8) + out, completion: .contentProcessed { _ in c.cancel() })
                }
                return
            }
            if path.hasPrefix("/now") {
                body = tsPeer || peer.hasPrefix("127.") ? (Remote.now?() ?? "{}") : "{}"; type = "application/json; charset=utf-8"
            } else if path.hasPrefix("/diag") {
                body = tsPeer || peer.hasPrefix("127.") ? (Remote.diag?() ?? "") : "only tailscale"; type = "text/plain; charset=utf-8"
            } else if path.hasPrefix("/s?") {
                let q = URLComponents(string: "http://x" + path)?.queryItems ?? []
                let t = q.first { $0.name == "q" }?.value ?? "", p = q.first { $0.name == "p" }?.value ?? ""
                body = self.check(p, peer) ?? "ok"; if body == "ok" { self.handle("search:" + t) }
                type = "text/plain; charset=utf-8"
            } else if path.hasPrefix("/t?") {
                let q = URLComponents(string: "http://x" + path)?.queryItems ?? []
                let t = q.first { $0.name == "s" }?.value ?? "", p = q.first { $0.name == "p" }?.value ?? ""
                body = self.check(p, peer) ?? "ok"; if body == "ok" { self.handle("text:" + t) }
                type = "text/plain; charset=utf-8"
            } else if path.hasPrefix("/k?") {
                let q = URLComponents(string: "http://x" + path)?.queryItems ?? []
                let key = q.first { $0.name == "k" }?.value ?? "", p = q.first { $0.name == "p" }?.value ?? ""
                body = self.check(p, peer) ?? "ok"; if body == "ok" { self.handle(key) }
                type = "text/plain; charset=utf-8"
            }
            let b = Data(body.utf8)
            let head = "HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nContent-Length: \(b.count)\r\nConnection: close\r\n\r\n"
            c.send(content: Data(head.utf8) + b, completion: .contentProcessed { _ in c.cancel() })
        }
    }
}
let REMOTE_HTML = """
<!doctype html><html lang="zh-Hant"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,viewport-fit=cover,user-scalable=no">
<meta name="apple-mobile-web-app-capable" content="yes"><meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<meta name="apple-mobile-web-app-title" content="影音盒"><link rel="apple-touch-icon" href="/apple-touch-icon.png"><link rel="icon" href="/apple-touch-icon.png"><title>影音盒</title><style>
:root{--bg:#000;--glass:rgba(118,118,128,.24);--glass2:rgba(118,118,128,.36);--t2:rgba(235,235,245,.6)}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent;margin:0;touch-action:manipulation}
html,body{overscroll-behavior:none;-webkit-text-size-adjust:100%}
body{background:var(--bg);color:#fff;font:17px -apple-system,"SF Pro Text",system-ui,sans-serif;padding:calc(env(safe-area-inset-top) + 14px) 20px calc(env(safe-area-inset-bottom) + 20px);display:flex;flex-direction:column;gap:22px;min-height:100vh;user-select:none;-webkit-user-select:none}
h1{font:700 30px -apple-system,"SF Pro Display",sans-serif;letter-spacing:.3px}
.top{display:flex;justify-content:space-between;align-items:center}
.pin{background:var(--glass);border:0;border-radius:10px;color:#fff;font:600 16px -apple-system;width:84px;padding:8px;text-align:center}
.search{display:flex;align-items:center;gap:8px;background:var(--glass);border-radius:12px;padding:0 6px 0 12px;height:44px}
.search svg{flex:none;opacity:.6}
.search input{flex:1;background:none;border:0;color:#fff;font:17px -apple-system;outline:none;min-width:0}
.search input::placeholder{color:var(--t2)}
.mic{flex:none;width:34px;height:34px;border-radius:50%;border:0;background:#0a84ff;color:#fff;display:grid;place-items:center}
.pad{position:relative;width:min(78vw,300px);aspect-ratio:1;margin:4px auto;border-radius:50%;background:radial-gradient(circle at 50% 35%,#2c2c2e,#1c1c1e 70%);box-shadow:inset 0 1px 0 rgba(255,255,255,.08),0 10px 30px rgba(0,0,0,.6)}
.pad button{position:absolute;border:0;background:none;color:rgba(255,255,255,.55);font-size:22px;width:33%;height:33%}
.pad .u{top:0;left:33.5%}.pad .d{bottom:0;left:33.5%}.pad .l{left:0;top:33.5%}.pad .r{right:0;top:33.5%}
.pad .ok{left:30%;top:30%;width:40%;height:40%;border-radius:50%;background:#3a3a3c;color:#fff;font:600 17px -apple-system;box-shadow:inset 0 1px 0 rgba(255,255,255,.12)}
.pad button:active{color:#fff}.pad .ok:active{background:#48484a}
.row{display:flex;gap:12px;justify-content:center}
.k{flex:1;max-width:110px;height:54px;border:0;border-radius:27px;background:var(--glass);color:#fff;font:600 15px -apple-system;display:flex;align-items:center;justify-content:center;gap:6px}
.k:active{background:var(--glass2)}
.sec{font:600 13px -apple-system;color:var(--t2);text-transform:uppercase;letter-spacing:.6px;margin:2px 4px -12px}
.st{color:var(--t2);font-size:13px;text-align:center;min-height:18px}
.tp{position:relative;height:190px;border-radius:22px;background:linear-gradient(180deg,#1f1f21,#161618);box-shadow:inset 0 1px 0 rgba(255,255,255,.07);touch-action:none;display:grid;place-items:center;color:rgba(235,235,245,.28);font:500 13px -apple-system;text-align:center;line-height:1.6}
.tp.on{background:linear-gradient(180deg,#262628,#1b1b1d)}
</style></head><body>
<div class="top"><h1>影音盒</h1><input class="pin" id="p" inputmode="numeric" maxlength="4" placeholder="密碼"></div>
<div class="search"><svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/></svg>
<input id="tx" placeholder="搜尋或打字" enterkeyhint="search" autocomplete="off">
<button class="mic" id="mic" aria-label="語音"><svg width="16" height="16" viewBox="0 0 24 24" fill="#fff"><rect x="9" y="2" width="6" height="12" rx="3"/><path d="M5 11a7 7 0 0014 0M12 18v4" stroke="#fff" stroke-width="2" fill="none" stroke-linecap="round"/></svg></button></div>
<div class="row"><button class="k" id="go">搜尋</button><button class="k" id="type">打進去</button><button class="k" data-k="bksp">⌫</button></div>
<div class="pad"><button class="u" data-k="up">▲</button><button class="l" data-k="left">◀</button><button class="ok" data-k="enter">OK</button><button class="r" data-k="right">▶</button><button class="d" data-k="down">▼</button></div>
<div class="sec">觸控板</div>
<div class="tp" id="tp">單指滑動：移動游標<br>點一下：點擊　雙指滑動：捲動</div>
<div class="row"><button class="k" data-k="back">‹ 返回</button><button class="k" data-k="play">⏯</button><button class="k" data-k="home">首頁</button></div>
<div class="row"><button class="k" data-k="voldown">−</button><button class="k" data-k="mute">靜音</button><button class="k" data-k="volup">＋</button></div>
<div class="sec">睡眠模式（調暗螢幕）</div>
<div class="row"><button class="k" data-k="dim50">暗</button><button class="k" data-k="dim20">很暗</button><button class="k" data-k="dim0">恢復</button></div>
<div class="st" id="st"></div>
<script>
// 擋掉 iPhone 的雙指縮放和雙擊放大
document.addEventListener('gesturestart',e=>e.preventDefault());document.addEventListener('gesturechange',e=>e.preventDefault());
let lastT=0;document.addEventListener('touchend',e=>{const n=Date.now();if(n-lastT<350&&!e.target.closest('input'))e.preventDefault();lastT=n},{passive:false});
const p=document.getElementById('p'),st=document.getElementById('st'),tx=document.getElementById('tx');p.value=localStorage.pin||'';
const msg=r=>st.textContent=r==='ok'?'':r==='badpin'?'密碼不對（點電腦首頁右上角的時間看密碼）':r;
async function call(u){localStorage.pin=p.value;if(navigator.vibrate)navigator.vibrate(8);const r=await fetch(u+'&p='+encodeURIComponent(p.value)).then(r=>r.text()).catch(()=>'連不上電腦');msg(r);return r}
document.querySelectorAll('[data-k]').forEach(b=>b.addEventListener('click',()=>call('/k?k='+b.dataset.k)));
document.getElementById('go').onclick=async()=>{if(!tx.value)return;if(await call('/s?q='+encodeURIComponent(tx.value))==='ok'){tx.value='';tx.blur()}};
document.getElementById('type').onclick=async()=>{if(!tx.value)return;if(await call('/t?s='+encodeURIComponent(tx.value))==='ok')tx.value=''};
tx.addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();document.getElementById('go').click()}});
// 語音：iPhone 的網頁不能直接開麥克風，改成叫出鍵盤，按鍵盤左下角的 🎤 說話
// 觸控板：單指移動游標、點一下點擊、雙指捲動。一次只送一個請求，送出中累積位移
(function(){const tp=document.getElementById('tp');let mx=0,my=0,wx=0,wy=0,busy=false,last=null,t0=0,moved=0,maxT=0,tapTimer=null;
function q(u){return fetch(u+'&p='+encodeURIComponent(p.value)).then(r=>r.text()).then(msg).catch(()=>msg('連不上電腦'))}
async function pump(){if(busy)return;if(mx||my){const dx=Math.round(mx),dy=Math.round(my);mx-=dx;my-=dy;if(dx||dy){busy=true;await q('/k?k=mv:'+dx+','+dy);busy=false;return pump()}}
if(wx||wy){const dx=Math.round(wx),dy=Math.round(wy);wx=0;wy=0;busy=true;await q('/k?k=wh:'+dx+','+dy);busy=false;return pump()}}
function avg(ts){let x=0,y=0;for(const t of ts){x+=t.clientX;y+=t.clientY}return{x:x/ts.length,y:y/ts.length,n:ts.length}}
tp.addEventListener('touchstart',e=>{e.preventDefault();tp.classList.add('on');last=avg(e.touches);if(e.touches.length===1){t0=Date.now();moved=0}maxT=Math.max(maxT,e.touches.length)},{passive:false});
tp.addEventListener('touchmove',e=>{e.preventDefault();const c=avg(e.touches);if(!last||c.n!==last.n){last=c;return}const dx=c.x-last.x,dy=c.y-last.y;last=c;moved+=Math.abs(dx)+Math.abs(dy);
if(c.n===1){const sp=Math.hypot(dx,dy),acc=1.6+Math.min(sp/6,2.4);mx+=dx*acc;my+=dy*acc}else{wx+=dx*3;wy+=dy*3}pump()},{passive:false});
tp.addEventListener('touchend',e=>{e.preventDefault();if(e.touches.length===0){tp.classList.remove('on');if(maxT===1&&moved<8&&Date.now()-t0<300){localStorage.pin=p.value;if(navigator.vibrate)navigator.vibrate(8);q('/k?k=click')}maxT=0;last=null}else last=avg(e.touches)},{passive:false});
})();
document.getElementById('mic').onclick=()=>{tx.focus();st.textContent='按鍵盤上的 🎤 說話，說完按「搜尋」'};
</script></body></html>
"""

// 游標小圓點不能吃掉點擊，點擊要穿過去給底下的網頁
final class PassThroughView: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }

final class App: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    var win: NSWindow!, home: Home!, web: WKWebView?, current: Site?
    let bar = NSView(), back = NSButton(), safari = NSButton()
    var autoHide = false, hideTimer: Timer?
    var awake: IOPMAssertionID = 0, remote: Remote?, loginItem: NSMenuItem?
    func applicationDidFinishLaunching(_ n: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--dump-tiles"), i + 1 < CommandLine.arguments.count {   // 開發用：把卡片存成圖檢查
            let dir = CommandLine.arguments[i + 1]
            for s in BUILTIN { if let im = drawnTile(s, size: NSSize(width: 500, height: 300)), let t = im.tiffRepresentation { try? NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(ICON_KEY[s.name] ?? "x").png")) } }
            exit(0)
        }
        let scr = NSScreen.main!.frame
        win = NSWindow(contentRect: scr, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        win.titlebarAppearsTransparent = true; win.titleVisibility = .hidden; win.backgroundColor = .black; win.delegate = self
        home = Home(frame: scr); home.onPick = { [weak self] s in self?.open(s) }; home.onAdd = { [weak self] in self?.addSite() }
        // 手機遙控器
        var pin = UserDefaults.standard.string(forKey: "pin") ?? ""
        if pin.isEmpty { pin = String(format: "%04d", Int.random(in: 0...9999)); UserDefaults.standard.set(pin, forKey: "pin") }
        remote = Remote(pin: pin) { [weak self] k in self?.remoteKey(k) }; remote?.start(); home.pin = pin
        // 接電視：螢幕數改變時，搬到外接螢幕
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.moveToTV() }
        // 記憶體守門員：每 2 分鐘看一次網頁用了多少記憶體
        Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in self?.memoryGuard() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.pullDiag() }
        Remote.diag = { [weak self] in self?.diagText() ?? "" }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.pullNow() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.pullAir() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in App.restCursor() }
        Remote.now = { [weak self] in
            var out = "{}"
            let get = { out = self?.nowJSON() ?? "{}" }
            if Thread.isMainThread { get() } else { DispatchQueue.main.sync(execute: get) }
            return out
        }
        win.contentView = home; win.makeKeyAndOrderFront(nil); win.makeFirstResponder(home)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.moveToTV(force: true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if !self.win.styleMask.contains(.fullScreen), let v = NSScreen.main?.visibleFrame { self.win.setFrame(v, display: true) } }
        NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] e in
            guard let self = self, self.autoHide, self.web != nil, let v = self.win.contentView else { return e }
            let y = v.convert(e.locationInWindow, from: nil).y
            if y > v.bounds.height - 40 { self.showBar() }
            return e
        }
        win.acceptsMouseMovedEvents = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self = self else { return e }
            if self.web == nil, self.airView != nil { self.dismissAir(); return nil }   // AirPlay 畫面：按任何鍵收起
            if e.keyCode == 53 && self.web != nil {      // Esc 回首頁（網頁本身全螢幕時先讓網頁處理）
                if self.win.firstResponder is WKWebView, self.isVideoFullscreen() { return e }
                self.goHome(); return nil
            }
            return e
        }
        let m = NSMenu(); let ai = NSMenuItem(); let am = NSMenu()
        am.addItem(withTitle: "回首頁", action: #selector(goHomeAction), keyEquivalent: "h").keyEquivalentModifierMask = [.command, .shift]
        am.addItem(withTitle: "重新整理", action: #selector(reload), keyEquivalent: "r")
        am.addItem(withTitle: "放大", action: #selector(zoomIn), keyEquivalent: "=")
        am.addItem(withTitle: "縮小", action: #selector(zoomOut), keyEquivalent: "-")
        am.addItem(withTitle: "預設大小", action: #selector(zoomReset), keyEquivalent: "0")
        am.addItem(.separator())
        am.addItem(withTitle: "睡眠模式（切換 暗／很暗／恢復）", action: #selector(cycleDim), keyEquivalent: "d").keyEquivalentModifierMask = [.command, .shift]
        for (t, v) in [("睡眠模式：暗", 50), ("睡眠模式：很暗", 20), ("睡眠模式：恢復正常亮度", 100)] { am.addItem(withTitle: t, action: #selector(dimMenu(_:)), keyEquivalent: "").tag = v }
        am.addItem(.separator())
        loginItem = am.addItem(withTitle: "開機自動開影音盒", action: #selector(toggleLogin), keyEquivalent: "")
        am.addItem(withTitle: "手機遙控器網址…", action: #selector(showRemote), keyEquivalent: "")
        am.addItem(.separator())
        am.addItem(withTitle: "結束影音盒", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for i in am.items where i.action != #selector(NSApplication.terminate(_:)) { i.target = self }
        if #available(macOS 13.0, *) { loginItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off }
        ai.submenu = am; m.addItem(ai)
        let ei = NSMenuItem(); let em = NSMenu(title: "編輯")
        em.addItem(withTitle: "拷貝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"); em.addItem(withTitle: "貼上", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        em.addItem(withTitle: "全選", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"); ei.submenu = em; m.addItem(ei)
        NSApp.mainMenu = m
    }
    func isVideoFullscreen() -> Bool { false }
    func open(_ s: Site) {
        if airView != nil { dismissAir() }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()                       // 登入狀態會記住
        cfg.mediaTypesRequiringUserActionForPlayback = []
        if #available(macOS 12.3, *) { cfg.preferences.isElementFullscreenEnabled = true }
        if s.tv { cfg.userContentController.addUserScript(WKUserScript(source: HIDE_YT_DEPRECATION_JS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)) }
        else { cfg.userContentController.addUserScript(WKUserScript(source: TVNAV_JS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)) }
        if !s.tv { cfg.applicationNameForUserAgent = "Version/16.6 Safari/605.1.15" }
        if s.name == "NETFLIX" { cfg.userContentController.addUserScript(WKUserScript(source: DIAG_JS, injectionTime: .atDocumentStart, forMainFrameOnly: false)) }
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let w = WKWebView(frame: home.bounds, configuration: cfg)
        if s.tv { w.customUserAgent = TV_UA } else { cfg.applicationNameForUserAgent = "Version/16.6 Safari/605.1.15" }
        if #available(macOS 13.3, *) { w.isInspectable = true }
        w.navigationDelegate = self; w.uiDelegate = self; w.allowsBackForwardNavigationGestures = true
        if #available(macOS 11.0, *), !s.tv { let z = UserDefaults.standard.double(forKey: "zoom." + s.url); w.pageZoom = z > 0 ? z : (ZOOM_DEFAULT[s.name] ?? 1.3) }
        w.load(URLRequest(url: URL(string: s.url)!))
        // 上面一條細工具列（不壓在網站上）：‹ 首頁、用 Safari 開、目前網站名稱
        let box = NSView(frame: home.bounds); box.autoresizingMask = [.width, .height]
        let H: CGFloat = 34; let top: CGFloat = win.styleMask.contains(.fullScreen) ? 0 : 28   // 視窗模式時讓出標題列
        bar.frame = NSRect(x: 0, y: box.bounds.height - H - top, width: box.bounds.width, height: H)
        bar.autoresizingMask = [.width, .minYMargin]; bar.wantsLayer = true; bar.layer?.backgroundColor = NSColor(white: 0.07, alpha: 1).cgColor
        bar.subviews.forEach { $0.removeFromSuperview() }
        let fs = win.styleMask.contains(.fullScreen)
        // 全螢幕：網站佔滿整個畫面，工具列平常藏起來，滑鼠移到最上面才出現
        w.frame = fs ? box.bounds : NSRect(x: 0, y: 0, width: box.bounds.width, height: box.bounds.height - H - top); w.autoresizingMask = [.width, .height]
        bar.alphaValue = fs ? 0 : 1; autoHide = fs
        box.addSubview(w); box.addSubview(bar)
        for (b, t, a, x, wd) in [(back, "‹ 首頁", #selector(goHomeAction), 10.0, 80.0), (safari, "用 Safari 開", #selector(openInSafari), 96.0, 104.0)] {
            b.title = t; b.bezelStyle = .recessed; b.target = self; b.action = a
            b.frame = NSRect(x: x, y: 5, width: wd, height: 24); bar.addSubview(b)
        }
        let lab = NSTextField(labelWithString: "\(s.name)　Esc 回首頁"); lab.textColor = NSColor(white: 1, alpha: 0.45); lab.font = .systemFont(ofSize: 12)
        lab.sizeToFit(); lab.frame.origin = NSPoint(x: 214, y: 9); bar.addSubview(lab)
        web = w; current = s
        win.contentView = box; win.makeFirstResponder(w)
        if awake == 0 { IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "影音盒播放中" as CFString, &awake) }
    }
    func showBar() {
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; bar.animator().alphaValue = 1 }
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            guard let self = self, self.autoHide else { return }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.3; self.bar.animator().alphaValue = 0 }
        }
    }
    // 進出全螢幕時重新排版
    func windowDidEnterFullScreen(_ n: Notification) { if let s = current, web != nil { relayout(s) } }
    func windowDidExitFullScreen(_ n: Notification) { if let s = current, web != nil { relayout(s) } }
    func relayout(_ s: Site) {
        guard let w = web, let box = w.superview else { return }
        let fs = win.styleMask.contains(.fullScreen), H: CGFloat = 34, top: CGFloat = fs ? 0 : 28
        bar.frame = NSRect(x: 0, y: box.bounds.height - H - top, width: box.bounds.width, height: H)
        w.frame = fs ? box.bounds : NSRect(x: 0, y: 0, width: box.bounds.width, height: box.bounds.height - H - top)
        autoHide = fs; bar.alphaValue = fs ? 0 : 1
    }

    // ---------- 遙控器按鍵 ----------
    // 手機打的字：模擬真的鍵盤輸入給目前的網頁（輸入框、YouTube 搜尋都吃）
    func typeText(_ t: String) {
        guard let w = web else { return }
        win.makeFirstResponder(w)
        for ch in t {
            let str = String(ch)
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: win.windowNumber, context: nil, characters: str, charactersIgnoringModifiers: str, isARepeat: false, keyCode: 0) {
                    win.sendEvent(e)
                }
            }
        }
    }
    func sendKeyCode(_ code: UInt16, _ ch: String) {
        guard let w = web else { return }
        win.makeFirstResponder(w)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: win.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code) { win.sendEvent(e) }
        }
    }
    // ---------- 手機觸控板：電視上畫一個小圓點當游標，對自己的視窗送滑鼠事件（不用輔助使用權限）----------
    var cursorPt: NSPoint? = nil, cursorHide: Timer?
    lazy var cursorView: NSView = {
        let v = PassThroughView(frame: NSRect(x: 0, y: 0, width: 26, height: 26)); v.wantsLayer = true
        v.layer?.cornerRadius = 13; v.layer?.backgroundColor = NSColor(white: 1, alpha: 0.92).cgColor
        v.layer?.borderColor = NSColor(white: 0, alpha: 0.35).cgColor; v.layer?.borderWidth = 2
        v.layer?.shadowColor = NSColor.black.cgColor; v.layer?.shadowOpacity = 0.6; v.layer?.shadowRadius = 6; v.layer?.shadowOffset = .zero
        return v
    }()
    func pointer(_ k: String) {
        guard let cv = win.contentView else { return }
        let b = cv.bounds
        var pt = cursorPt ?? NSPoint(x: b.midX, y: b.midY)
        if cursorView.superview !== cv || cv.subviews.last !== cursorView { cursorView.removeFromSuperview(); cv.addSubview(cursorView, positioned: .above, relativeTo: nil) }
        let ts = ProcessInfo.processInfo.systemUptime
        if k.hasPrefix("mv:") {
            let a = k.dropFirst(3).split(separator: ",").compactMap { Double($0) }; guard a.count == 2 else { return }
            pt.x = min(max(pt.x + a[0], 2), b.width - 2); pt.y = min(max(pt.y - a[1], 2), b.height - 2)   // 手機往下滑＝螢幕座標 y 變小
            if let e = NSEvent.mouseEvent(with: .mouseMoved, location: pt, modifierFlags: [], timestamp: ts, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { win.sendEvent(e) }
            if autoHide && pt.y > b.height - 40 { bar.animator().alphaValue = 1 }
        } else if k == "click" {
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: t, location: pt, modifierFlags: [], timestamp: ts, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseDown ? 1 : 0) { win.sendEvent(e) }
            }
            cursorView.layer?.backgroundColor = NSColor.systemBlue.cgColor
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.cursorView.layer?.backgroundColor = NSColor(white: 1, alpha: 0.92).cgColor }
        } else if k.hasPrefix("wh:") {
            let a = k.dropFirst(3).split(separator: ",").compactMap { Int32($0) }; guard a.count == 2 else { return }
            let sp = win.convertPoint(toScreen: pt); let mainH = NSScreen.screens.first?.frame.height ?? 0
            if let ce = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: a[1], wheel2: a[0], wheel3: 0) {
                ce.location = CGPoint(x: sp.x, y: mainH - sp.y)
                if let e = NSEvent(cgEvent: ce) { win.sendEvent(e) }
            }
        }
        cursorPt = pt
        cursorView.frame.origin = NSPoint(x: pt.x - 13, y: pt.y - 13); cursorView.isHidden = false; cursorView.alphaValue = 1
        cursorHide?.invalidate(); cursorHide = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.cursorView.animator().alphaValue = 0 }
    }
    func remoteKey(_ k: String) {
        NSApp.activate(ignoringOtherApps: true)
        if k.hasPrefix("text:") { typeText(String(k.dropFirst(5))); return }
        if k.hasPrefix("search:") { search(String(k.dropFirst(7))); return }
        if k == "bksp" { sendKeyCode(51, "\u{8}"); return }
        if k.hasPrefix("mv:") || k.hasPrefix("wh:") || k == "click" { pointer(k); return }
        if k.hasPrefix("open:") {   // 直接開某個網站，例如 open:YouTube
            let name = String(k.dropFirst(5))
            guard let site = allSites().first(where: { $0.name == name }) else { return }
            if current?.name == name { return }
            if web != nil { goHome(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.open(site) } } else { open(site) }
            return
        }
        if web == nil, airView != nil, ["left", "right", "up", "down", "enter", "back", "home"].contains(k) { dismissAir(); return }
        if web == nil {
            switch k {
            case "left": home.move(to: home.idx - 1); case "right": home.move(to: home.idx + 1)
            case "up": if home.idx >= DOCK_COUNT { home.move(to: home.idx - DOCK_COUNT) }; case "down": if home.idx < DOCK_COUNT { home.move(to: min(home.idx + DOCK_COUNT, home.tiles.count - 1)) }
            case "enter": home.activate()
            default: break
            }
        } else {
            let codes = ["left": 37, "up": 38, "right": 39, "down": 40, "enter": 13, "back": 27]
            if let code = codes[k] {
                // 對網頁送鍵盤事件（YouTube 電視版、Netflix 都吃方向鍵）
                let name = ["left": "ArrowLeft", "up": "ArrowUp", "right": "ArrowRight", "down": "ArrowDown", "enter": "Enter", "back": "Escape"][k]!
                let js = """
                (function(){for(const t of ['keydown','keyup']){const e=new KeyboardEvent(t,{key:'\(name)',code:'\(name)',bubbles:true,cancelable:true});
                Object.defineProperty(e,'keyCode',{get:()=>\(code)});Object.defineProperty(e,'which',{get:()=>\(code)});
                (document.activeElement||document.body).dispatchEvent(e);}})();
                """
                web?.evaluateJavaScript(js)
                if k == "back" && current?.tv != true { web?.goBack() }
            }
            if k == "play" { web?.evaluateJavaScript("(function(){const v=document.querySelector('video');if(v){v.paused?v.play():v.pause()}})()") }
            if k == "home" { goHome() }
        }
        switch k {
        case "volup": runAS("set volume output volume ((output volume of (get volume settings)) + 8)")
        case "voldown": runAS("set volume output volume ((output volume of (get volume settings)) - 8)")
        case "mute": runAS("set volume output muted (not (output muted of (get volume settings)))")
        case "dim50": setDim(50); case "dim20": setDim(20); case "dim0": setDim(100)
        default: break
        }
    }
    // 依目前網站直接打開搜尋結果；在首頁就用 YouTube 搜
    func search(_ q: String) {
        let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        if web == nil, let yt = BUILTIN.first(where: { $0.tv }) { open(yt); DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.search(q) }; return }
        guard let s = current, let w = web else { return }
        switch s.name {
        case "NETFLIX": w.load(URLRequest(url: URL(string: "https://www.netflix.com/search?q=\(enc)")!))
        case "Spotify": w.load(URLRequest(url: URL(string: "https://open.spotify.com/search/\(enc)")!))
        case "Apple Music": w.load(URLRequest(url: URL(string: "https://music.apple.com/tw/search?term=\(enc)")!))
        case "StreetVoice": w.load(URLRequest(url: URL(string: "https://streetvoice.com/search/?q=\(enc)")!))
        case "YouTube":
            w.load(URLRequest(url: URL(string: "https://www.youtube.com/tv#/search")!))
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.typeText(q); self.sendKeyCode(36, "\r") }
        default: typeText(q); sendKeyCode(36, "\r")
        }
    }
    // ---------- 播放診斷（遠端讀：/diag，只限本機與 Tailscale）----------
    var diag: [String] = []
    func dlog(_ m: String) { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; diag.append(f.string(from: Date()) + " app " + m); if diag.count > 600 { diag.removeFirst(200) } }
    func pullDiag() {
        guard let w = web, current?.name == "NETFLIX" else { return }
        w.evaluateJavaScript("(function(){const d=window.__tvdiag||[];const o=d.splice(0,d.length);return JSON.stringify({u:location.href,l:o})})()") { [weak self] r, _ in
            guard let self = self, let str = r as? String, let d = str.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
            let lines = (j["l"] as? [String]) ?? []
            if !lines.isEmpty { self.diag.append("-- " + ((j["u"] as? String) ?? "")); self.diag.append(contentsOf: lines) }
            if self.diag.count > 600 { self.diag.removeFirst(self.diag.count - 400) }
        }
    }
    func diagText() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersionString
        return "影音盒診斷  macOS \(v)\n" + diag.joined(separator: "\n")
    }
    func runAS(_ src: String) { NSAppleScript(source: src)?.executeAndReturnError(nil) }
    // ---------- 睡眠模式：把電視（外接螢幕）調暗 ----------
    // 用顯示卡的色彩表（gamma）把畫面整體壓暗，任何電視／螢幕都適用；App 結束或按恢復就回原本亮度。
    // 不改電視本身的背光設定，所以電視設定裡的亮度不會變。
    var dimLevel = 100
    func dimTargets() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n)
        let all = Array(ids.prefix(Int(n)))
        let ext = all.filter { CGDisplayIsBuiltin($0) == 0 }
        return ext.isEmpty ? all : ext
    }
    @objc func dimMenu(_ m: NSMenuItem) { setDim(m.tag) }
    @objc func cycleDim() { setDim(dimLevel == 100 ? 50 : (dimLevel == 50 ? 20 : 100)) }
    func setDim(_ pct: Int) {
        dimLevel = pct
        if pct >= 100 { CGDisplayRestoreColorSyncSettings(); toast("睡眠模式關閉，恢復亮度"); return }
        let k = Float(pct) / 100
        for id in dimTargets() { CGSetDisplayTransferByFormula(id, 0, k, 1, 0, k, 1, 0, k, 1) }
        toast(pct >= 50 ? "睡眠模式：暗" : "睡眠模式：很暗")
    }
    func applicationWillTerminate(_ n: Notification) { CGDisplayRestoreColorSyncSettings() }
    func toast(_ msg: String) {
        guard let v = win.contentView else { return }
        let t = NSTextField(labelWithString: msg); t.font = .systemFont(ofSize: 22, weight: .semibold); t.textColor = .white
        t.wantsLayer = true; t.layer?.backgroundColor = NSColor(white: 0, alpha: 0.8).cgColor; t.layer?.cornerRadius = 12
        t.alignment = .center; t.sizeToFit(); t.frame.size.width += 40; t.frame.size.height += 18
        t.frame.origin = NSPoint(x: (v.bounds.width - t.frame.width) / 2, y: v.bounds.height - 120); v.addSubview(t)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { t.removeFromSuperview() }
    }
    // ---------- 接電視自動切過去 ----------
    func moveToTV(force: Bool = false) {
        if dimLevel < 100 { let l = dimLevel; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.setDim(l) } }
        let ext = NSScreen.screens.first { s in
            let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            return CGDisplayIsBuiltin(id) == 0
        }
        let target = ext ?? NSScreen.main!
        if !force && win.screen == target { return }
        let wasFS = win.styleMask.contains(.fullScreen)
        let go = {
            self.win.setFrame(target.frame, display: true)
            self.win.toggleFullScreen(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if !self.win.styleMask.contains(.fullScreen) { self.win.setFrame(target.visibleFrame, display: true) } }
        }
        if wasFS { win.toggleFullScreen(nil); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { go() } } else { go() }
        if ext != nil && !force { toast("偵測到電視，已切到電視") }
    }
    // ---------- 記憶體守門員 ----------
    func memoryGuard() {
        guard let w = web else { return }
        let p = Process(); p.launchPath = "/bin/ps"; p.arguments = ["-axo", "rss=,comm="]
        let pipe = Pipe(); p.standardOutput = pipe; try? p.run(); p.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let kb = out.split(separator: "\n").filter { $0.contains("WebContent") }.compactMap { Int($0.split(separator: " ").first ?? "") }.reduce(0, +)
        guard kb > 2_500_000 else { return }   // 超過約 2.5 GB
        if w.url?.path.contains("/watch") == true { dlog("記憶體 \(kb / 1024) MB，在播放頁不重新整理"); return }   // 播放頁正在載入影片時不能打斷
        w.evaluateJavaScript("(function(){const v=document.querySelector('video');return v?(!v.paused):false})()") { [weak self] r, _ in
            if (r as? Bool) == true { return }   // 正在播就不打擾
            self?.dlog("記憶體 \(kb / 1024) MB，自動重新整理"); self?.toast("網頁用掉太多記憶體，自動重新整理"); w.reload()
        }
    }
    // ---------- 開機自動開 ----------
    @objc func toggleLogin() {
        if #available(macOS 13.0, *) {
            let s = SMAppService.mainApp
            try? (s.status == .enabled ? s.unregister() : s.register())
            loginItem?.state = s.status == .enabled ? .on : .off
            toast(s.status == .enabled ? "開機會自動打開影音盒" : "已取消開機自動開")
        }
    }
    @objc func showRemote() {
        let a = NSAlert(); a.messageText = "手機遙控器"
        let ts = Remote.tsURL().map { "\n\n不在同一個 Wi-Fi（手機開著 Tailscale）：\n\($0)" } ?? ""
        a.informativeText = "手機和這台電腦連同一個 Wi-Fi，用 Safari 打開：\n\n\(Remote.url())\(ts)\n\n密碼：\(remote?.pin ?? "")\n\n建議把網頁「加入主畫面」，下次一點就開。"
        a.runModal()
    }
    // ---------- 自己加網站 ----------
    func addSite() {
        let a = NSAlert(); a.messageText = "加一個網站到首頁"; a.addButton(withTitle: "加入"); a.addButton(withTitle: "取消")
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 58))
        let name = NSTextField(frame: NSRect(x: 0, y: 32, width: 300, height: 24)); name.placeholderString = "名稱，例如 巴哈動畫瘋"
        let url = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24)); url.placeholderString = "網址，例如 https://ani.gamer.com.tw"
        v.addSubview(name); v.addSubview(url); a.accessoryView = v; a.window.initialFirstResponder = name
        guard a.runModal() == .alertFirstButtonReturn else { return }
        var u = url.stringValue.trimmingCharacters(in: .whitespaces); if !u.hasPrefix("http") { u = "https://" + u }
        guard URL(string: u) != nil, !name.stringValue.isEmpty else { return }
        var arr = UserDefaults.standard.array(forKey: "custom") as? [[String: String]] ?? []
        arr.append(["name": name.stringValue, "url": u]); UserDefaults.standard.set(arr, forKey: "custom")
        if let h = URL(string: u)?.host, let iu = URL(string: "https://www.google.com/s2/favicons?domain=\(h)&sz=256") {
            try? FileManager.default.createDirectory(at: SUPPORT, withIntermediateDirectories: true)
            URLSession.shared.dataTask(with: iu) { d, _, _ in
                if let d = d { try? d.write(to: SUPPORT.appendingPathComponent(h + ".png")) }
                DispatchQueue.main.async { self.home.rebuild() }
            }.resume()
        }
        home.rebuild(); win.makeFirstResponder(home)
    }

    @objc func zoomIn() { zoom(0.1) }
    @objc func zoomOut() { zoom(-0.1) }
    @objc func zoomReset() { zoom(0, reset: true) }
    func zoom(_ d: Double, reset: Bool = false) {
        guard #available(macOS 11.0, *), let w = web, let s = current, !s.tv else { return }
        let z = reset ? (ZOOM_DEFAULT[s.name] ?? 1.3) : max(0.6, min(3.0, Double(w.pageZoom) + d))
        w.pageZoom = z; UserDefaults.standard.set(z, forKey: "zoom." + s.url); toast("大小 \(Int(z * 100))%")
    }
    // /now 用：目前開著的網站在播什麼。優先用網頁自己報給系統的媒體資訊（mediaSession），
    // 再退回 Netflix 片名欄、og:title、頁面標題
    var nowState = "", nowPos = 0.0, nowDur = 0.0, nowMeta: [String: String] = [:]
    static let NOW_JS = """
    (function(){var v=document.querySelector('video')||document.querySelector('audio');
    var ms=navigator.mediaSession,m=ms&&ms.metadata,art='';
    if(m&&m.artwork&&m.artwork.length){art=m.artwork[m.artwork.length-1].src||''}
    var og=function(p){var e=document.querySelector('meta[property="'+p+'"]');return e?(e.content||''):''};
    var nt=document.querySelector('[data-uia="video-title"]');
    var st=v?(v.paused?'paused':'playing'):((ms&&ms.playbackState&&ms.playbackState!=='none')?ms.playbackState:'');
    return [st,v?(v.currentTime||0):0,(v&&isFinite(v.duration))?v.duration:0,
      m?(m.title||''):'',m?(m.artist||''):'',m?(m.album||''):'',art,og('og:title'),og('og:image'),
      nt?nt.innerText.replace(/\\s*\\n+\\s*/g,' · '):'',document.title||''];})()
    """
    func pullNow() {
        guard let w = web else { nowState = ""; nowPos = 0; nowDur = 0; nowMeta = [:]; return }
        w.evaluateJavaScript(App.NOW_JS) { [weak self] r, _ in
            let a = r as? [Any] ?? []
            func str(_ i: Int) -> String { i < a.count ? (a[i] as? String ?? "") : "" }
            func num(_ i: Int) -> Double { i < a.count ? ((a[i] as? NSNumber)?.doubleValue ?? 0) : 0 }
            self?.nowState = str(0); self?.nowPos = num(1); self?.nowDur = num(2)
            self?.nowMeta = ["m_title": str(3), "m_artist": str(4), "m_album": str(5), "m_art": str(6),
                             "og_title": str(7), "og_image": str(8), "nf_title": str(9), "doc_title": str(10)]
        }
    }
    func nowJSON() -> String {
        let sites = allSites().map { $0.name }
        guard let s = current, let w = web else {
            guard let j = try? JSONSerialization.data(withJSONObject: ["sites": sites]), let t = String(data: j, encoding: .utf8) else { return "{}" }
            return t
        }
        var d: [String: Any] = ["site": s.name, "title": cleanTitle(w.title ?? s.name), "url": w.url?.absoluteString ?? s.url, "state": nowState,
                                "pos": Int(nowPos * 1000), "dur": Int(nowDur * 1000), "sites": sites]
        for (k, v) in nowMeta where !v.isEmpty { d[k] = v }
        guard let j = try? JSONSerialization.data(withJSONObject: d), let t = String(data: j, encoding: .utf8) else { return "{}" }
        return t
    }
    // 影音盒在最前面、滑鼠 20 秒沒動沒按就藏起來；一動系統會自己顯示回來
    static func restCursor() {
        guard NSApp.isActive else { return }
        let kinds: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .rightMouseDragged, .scrollWheel]
        let idle = kinds.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
        if idle >= 20 { NSCursor.setHiddenUntilMouseMoves(true) }
    }
    // ---------- AirPlay 正在播放 ----------
    // 只在首頁時問（看網站時不打擾）；按任何鍵或點一下收起，同一首不再跳出，換歌才會再出現
    var airView: AirView?, airShownKey = "", airDismissedKey = "", airCoverID = "", airFrom = "", airStopAt: Date?
    // defaults write local.tvbox.app air.url http://127.0.0.1:8787　沒設定就不會去問
    static let AIR_URL = UserDefaults.standard.string(forKey: "air.url") ?? ""
    static let AIR_NAME = UserDefaults.standard.string(forKey: "air.name") ?? "這台 Mac"
    func pullAir() {
        guard !App.AIR_URL.isEmpty, web == nil, let u = URL(string: App.AIR_URL + "/api/air") else { return }
        var r = URLRequest(url: u); r.timeoutInterval = 1.5
        URLSession.shared.dataTask(with: r) { [weak self] d, _, _ in
            let j = d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            DispatchQueue.main.async { self?.airUpdate(j) }
        }.resume()
    }
    func airUpdate(_ j: [String: Any]) {
        guard web == nil else { return }
        let playing = j["playing"] as? Bool ?? false, title = j["title"] as? String ?? ""
        let artist = j["artist"] as? String ?? "", album = j["album"] as? String ?? "", cid = j["cover_id"] as? String ?? "", from = j["from"] as? String ?? ""
        let key = title + "|" + artist
        if !playing || title.isEmpty {
            // 停了：等 6 秒（換歌中間會短暫停一下）再收起
            if airView != nil { if airStopAt == nil { airStopAt = Date() } else if Date().timeIntervalSince(airStopAt!) > 6 { hideAir() } }
            return
        }
        airStopAt = nil
        if key == airDismissedKey { return }
        if airView == nil {
            let v = AirView(frame: home.bounds); v.autoresizingMask = [.width, .height]; v.alphaValue = 0
            v.onDismiss = { [weak self] in self?.dismissAir() }
            home.addSubview(v); airView = v
            NSAnimationContext.runAnimationGroup { $0.duration = 0.5; v.animator().alphaValue = 1 }
            airShownKey = ""; airCoverID = ""
        }
        airView?.tick()
        if key == airShownKey && cid == airCoverID && from == airFrom { return }
        let show = { [weak self] (img: NSImage?) in
            guard let self = self, let v = self.airView else { return }
            v.show(title: title, artist: artist, album: album, from: from, image: img); self.airFrom = from; self.airShownKey = key; self.airCoverID = cid
        }
        guard !cid.isEmpty, let cu = URL(string: App.AIR_URL + "/api/aircover?i=" + cid) else { show(nil); return }
        URLSession.shared.dataTask(with: cu) { d, _, _ in
            let img = d.flatMap { NSImage(data: $0) }
            DispatchQueue.main.async { show(img) }
        }.resume()
    }
    func dismissAir() { airDismissedKey = airShownKey; hideAir() }
    func hideAir() {
        guard let v = airView else { return }
        airView = nil; airStopAt = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; v.animator().alphaValue = 0 }) { v.removeFromSuperview() }
        win.makeFirstResponder(home)
    }
    @objc func goHomeAction() { goHome() }
    func goHome() {
        guard let w = web, let s = current else { return }
        // 先存繼續觀看（截一張目前畫面），再把網頁關掉
        let u = w.url?.absoluteString ?? s.url, title = w.title ?? s.name
        let cfg = WKSnapshotConfiguration(); cfg.snapshotWidth = 640
        w.takeSnapshot(with: cfg) { [weak self] img, _ in
            try? FileManager.default.createDirectory(at: SUPPORT, withIntermediateDirectories: true)
            let path = SUPPORT.appendingPathComponent("continue_\(ICON_KEY[s.name] ?? String(abs(s.name.hashValue))).jpg").path
            if let img = img, let t = img.tiffRepresentation, let jpg = NSBitmapImageRep(data: t)?.representation(using: .jpeg, properties: [.compressionFactor: 0.8]) {
                try? jpg.write(to: URL(fileURLWithPath: path))
            }
            var arr = UserDefaults.standard.array(forKey: "continue") as? [[String: String]] ?? []
            arr.removeAll { $0["site"] == s.name }
            if u.hasPrefix("http") && !u.contains("/login") && !u.contains("signin") {
                arr.insert(["site": s.name, "url": u, "title": title, "snap": path], at: 0)
            }
            UserDefaults.standard.set(Array(arr.prefix(3)), forKey: "continue")
            self?.teardown(w)
            self?.home.rebuild()
        }
    }
    func teardown(_ w: WKWebView) {
        w.stopLoading(); w.loadHTMLString("", baseURL: nil); w.removeFromSuperview()   // 整個丟掉，釋放記憶體
        web = nil; current = nil
        win.contentView = home; win.makeFirstResponder(home)
        if awake != 0 { IOPMAssertionRelease(awake); awake = 0 }
    }
    @objc func reload() { web?.reload() }
    @objc func openInSafari() {
        if let u = web?.url ?? current.flatMap({ URL(string: $0.url) }) {
            NSWorkspace.shared.open([u], withApplicationAt: URL(fileURLWithPath: "/Applications/Safari.app"), configuration: NSWorkspace.OpenConfiguration())
        }
    }
    // 新視窗（target=_blank）：同一頁開，不另開視窗
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { dlog("網頁程序當掉（WebContent terminated），重新載入"); w.reload() }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { dlog("didFail \(e.localizedDescription)") }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { dlog("didFailProvisional \(e.localizedDescription)") }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url, u.scheme?.hasPrefix("http") == true { w.load(a.request) }
        return nil
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let d = App(); app.delegate = d
app.setActivationPolicy(.regular)
app.run()
