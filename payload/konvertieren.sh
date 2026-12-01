#!/bin/bash
# =============================================================================
#  Konvertieren – Rechtsklick-Konverter für Bilder, Videos und Audio (macOS)
#  Wird von der Schnellaktion „Datei konvertieren“ mit den markierten Dateien
#  aufgerufen. Kompatibel mit /bin/bash 3.2 (macOS-Standard).
# =============================================================================

VERSION="1.7"

DIR="$(cd "$(dirname "$0")" && pwd)"
FFMPEG="$DIR/ffmpeg"
LOG="${KONVERTIEREN_LOG:-$HOME/Library/Logs/Konvertieren.log}"   # Test-Schalter: eigenes Protokoll
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
mkdir -p "$(dirname "$LOG")"

# Protokoll klein halten: ab 1 MB nur die letzten 2000 Zeilen behalten
if [ "$(stat -f %z "$LOG" 2>/dev/null || echo 0)" -gt 1048576 ]; then
  tail -n 2000 "$LOG" >"$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/konvertieren.XXXXXX")"
UIPID=""
trap '[ -n "$UIPID" ] && kill "$UIPID" 2>/dev/null; rm -rf "$TMP"' EXIT

# ---------------------------------------------------------------------------
#  Dialoge (Texte werden als Argumente übergeben → keine Probleme mit
#  Anführungszeichen oder Umlauten in Dateinamen)
# ---------------------------------------------------------------------------
notify() {
  osascript - "$1" >/dev/null 2>&1 <<'EOF'
on run argv
  display notification (item 1 of argv) with title "Konvertieren"
end run
EOF
}

alert() {
  # Test-Schalter: Hinweis nur ins Protokoll, kein Fenster
  [ -n "$KONVERTIEREN_AUSWAHL" ] && { echo "HINWEIS: $1" >>"$LOG"; return; }
  osascript - "$1" >/dev/null 2>&1 <<'EOF'
on run argv
  activate
  display alert "Konvertieren" message (item 1 of argv) as warning
end run
EOF
}

# ---------------------------------------------------------------------------
#  Fortschrittsfenster: läuft im Hintergrund, liest $TMP/status (Text, Dauer,
#  fertige Dateien, Gesamtzahl) und $TMP/progress (ffmpeg -progress).
#  Erscheint erst nach 1 s. „Abbrechen“ legt $TMP/abbruch an und beendet ffmpeg.
# ---------------------------------------------------------------------------
progress_ui() {
  # exec: der Hintergrund-Prozess IST dann osascript → „kill $UIPID“ schließt das Fenster
  exec osascript -l JavaScript - "$TMP" "$$" <<'EOF'
ObjC.import('AppKit'); ObjC.import('stdlib');
var cancelled = false;
ObjC.registerSubclass({
  name: 'KonvertierenProgress',
  methods: { 'cancel:': { types: ['void', ['id']], implementation: function () { cancelled = true; } } }
});
function readFile(p) {
  var s = $.NSString.stringWithContentsOfFileEncodingError(p, $.NSUTF8StringEncoding, null);
  return (s && !s.isNil()) ? s.js : '';
}
function run(argv) {
  var dir = argv[0], ppid = argv[1];
  delay(1);
  if (!$.NSFileManager.defaultManager.fileExistsAtPath(dir)) return;
  var app = $.NSApplication.sharedApplication;
  app.setActivationPolicy($.NSApplicationActivationPolicyAccessory);
  app.finishLaunching;
  var W = 400, H = 118;
  var panel = $.NSPanel.alloc.initWithContentRectStyleMaskBackingDefer($.NSMakeRect(0, 0, W, H),
    $.NSWindowStyleMaskTitled | $.NSWindowStyleMaskNonactivatingPanel, $.NSBackingStoreBuffered, false);
  panel.title = 'Datei konvertieren';
  panel.level = $.NSFloatingWindowLevel;
  panel.hidesOnDeactivate = false;
  var cv = panel.contentView;
  var text = $.NSTextField.labelWithString('Konvertiere …');
  text.frame = $.NSMakeRect(20, 82, W - 40, 18);
  text.lineBreakMode = $.NSLineBreakByTruncatingMiddle;
  cv.addSubview(text);
  var bar = $.NSProgressIndicator.alloc.initWithFrame($.NSMakeRect(20, 56, W - 40, 20));
  bar.indeterminate = false; bar.minValue = 0; bar.maxValue = 100;
  cv.addSubview(bar);
  var info = $.NSTextField.labelWithString('');
  info.frame = $.NSMakeRect(20, 20, 220, 18);
  info.textColor = $.NSColor.secondaryLabelColor;
  cv.addSubview(info);
  var target = $.KonvertierenProgress.alloc.init;
  var btn = $.NSButton.buttonWithTitleTargetAction('Abbrechen', target, 'cancel:');
  btn.frame = $.NSMakeRect(W - 120, 12, 100, 32);
  btn.keyEquivalent = '\u001b';
  cv.addSubview(btn);
  panel.center;
  panel.orderFrontRegardless;

  var started = $.NSDate.date;
  var fm = $.NSFileManager.defaultManager;
  while (!cancelled) {
    if (!fm.fileExistsAtPath(dir)) return;   // Skript ist fertig (oder abgestürzt)
    // Achtung: $.NSEventMaskAny kommt in JXA als 2^63 an und passt auf kein Ereignis → Klicks kämen nie an
    var ev = app.nextEventMatchingMaskUntilDateInModeDequeue(0xFFFFFFFF,
      $.NSDate.dateWithTimeIntervalSinceNow(0.25), $.NSDefaultRunLoopMode, true);
    if (ev && !ev.isNil()) app.sendEvent(ev);
    var st = readFile(dir + '/status').split('\n');
    if (st.length < 4) continue;
    var dur = parseFloat(st[1]) || 0, done = parseInt(st[2]) || 0, total = parseInt(st[3]) || 1;
    var frac = 0, pr = readFile(dir + '/progress'), m = pr.match(/[^]*out_time_us=(\d+)/);   // letzter Wert
    if (dur > 0 && m) frac = Math.min(1, parseInt(m[1]) / 1e6 / dur);
    var pct = Math.round((done + frac) / total * 100);
    text.stringValue = st[0];
    if (dur > 0 || total > 1) {
      bar.indeterminate = false; bar.doubleValue = pct;
      info.stringValue = (total > 1 ? 'Datei ' + Math.min(done + 1, total) + ' von ' + total + ' · ' : '') + pct + ' %';
    } else {
      bar.indeterminate = true; bar.startAnimation(null); info.stringValue = '';
    }
  }
  $.NSString.stringWithString('1').writeToFileAtomicallyEncodingError(dir + '/abbruch', true, $.NSUTF8StringEncoding, null);
  text.stringValue = 'Wird abgebrochen …';
  $.system('/usr/bin/pkill -KILL -P ' + ppid + ' -x ffmpeg');   // Teilergebnis liegt nur im Temp-Ordner
  delay(0.3);
}
EOF
}
# set_status <text> [dauer in s] – für das Fortschrittsfenster
set_status() {
  printf '%s\n%s\n%s\n%s\n' "$1" "${2:-$CUR_DUR}" "$DONE" "$TOTAL" >"$TMP/status.tmp" && mv "$TMP/status.tmp" "$TMP/status"
}
cancelled() { [ -e "$TMP/abbruch" ]; }

# choose <Frage> <Name 2. Menü> <image|video|audio> <Formate mit Max.-Größe, kommagetrennt>
#        <Vorauswahl „Format|Stufe“ oder leer> "Format|Stufe 1|Stufe 2" "Format|Stufe 1" ...
# Dialog wie Apples „Bild konvertieren“: Format, darunter Qualität/Größe (passt
# sich dem Format an), bei Bildern „Bildgröße ändern“ (Breite × Höhe) und
# „Metadaten entfernen“, bei Video/Audio „Kürzen“ (bei Standbildern „Bestimmter
# Zeitpunkt“), bei Video „Ohne Ton“, dazu „Maximale Dateigröße“.
# Gibt „Format|Stufe|Breite|Höhe|MaxBytes|Start|Ende|OhneTon|OhneMeta“ aus
# (Zeiten in Sekunden; leer = Abbruch).
choose() {
  # Nur zum Testen: KONVERTIEREN_AUSWAHL="MP4|720p|||" überspringt den Dialog
  if [ -n "$KONVERTIEREN_AUSWAHL" ]; then
    echo "MENÜ: $*" >>"$LOG"; echo "$KONVERTIEREN_AUSWAHL"; return
  fi
  osascript -l JavaScript - "$@" 2>>"$LOG" <<'EOF'
ObjC.import('AppKit');
var specs = [], maxFormats = [], kind = '', isImage = false, hasTrim = false;
var fPopup, qPopup, qLabel, qText, cbSize, wField, hField, cbMax, maxField, unitPopup, win;
var cbTrim, fromLabel, fromField, toLabel, toField, cbMute, cbMeta;
function isStill(s) { return kind === 'video' && (s[0] === 'JPG' || s[0] === 'PNG'); }

function fill(i) {
  var s = specs[i];
  qPopup.removeAllItems;
  for (var j = 1; j < s.length; j++) qPopup.addItemWithTitle(s[j]);
}
function update() {
  var s = specs[fPopup.indexOfSelectedItem];
  var custom = isImage && cbSize.state == 1, still = isStill(s);
  var atTime = still && hasTrim && cbTrim.state == 1;
  qPopup.enabled = !custom && !atTime && s.length > 2;
  qLabel.stringValue = still ? 'Bild:' : qText;
  if (isImage) { wField.enabled = custom; hField.enabled = custom; }
  if (hasTrim) {
    cbTrim.title = still ? 'Bestimmter Zeitpunkt' : 'Kürzen';
    fromLabel.stringValue = still ? 'bei' : 'von';
    toLabel.hidden = still; toField.hidden = still;
    fromField.enabled = cbTrim.state == 1; toField.enabled = cbTrim.state == 1;
  }
  if (kind === 'video') {
    var canMute = s[0] === 'MP4' || s[0] === 'MOV';
    if (!canMute) cbMute.state = 0;
    cbMute.enabled = canMute;
  }
  var canMax = maxFormats.indexOf(s[0]) >= 0;
  if (!canMax) cbMax.state = 0;
  cbMax.enabled = canMax;
  maxField.enabled = canMax && cbMax.state == 1;
  unitPopup.enabled = maxField.enabled;
}
ObjC.registerSubclass({
  name: 'KonvertierenTarget',
  methods: {
    'formatChanged:': { types: ['void', ['id']],
      implementation: function (sender) { fill(sender.indexOfSelectedItem); update(); } },
    'toggled:': { types: ['void', ['id']],
      implementation: function (sender) {
        update();
        if (sender.state != 1) return;
        if (isImage && sender.isEqual(cbSize)) win.makeFirstResponder(wField);
        else if (hasTrim && sender.isEqual(cbTrim)) win.makeFirstResponder(fromField);
        else if (sender.isEqual(cbMax)) win.makeFirstResponder(maxField);
      } }
  }
});
function num(f) {   // Zahl aus Textfeld, Komma erlaubt; leer → 0, ungültig → -1
  var t = f.stringValue.js.trim().replace(',', '.');
  if (t === '') return 0;
  return /^\d+(\.\d+)?$/.test(t) ? parseFloat(t) : -1;
}
function secs(f) {  // Zeit aus Textfeld: „15“, „1:05“, „1:02:03“, „0:05,5“; leer → null, ungültig → -1
  var t = f.stringValue.js.trim().replace(',', '.');
  if (t === '') return null;
  if (!/^(\d+:){0,2}\d+(\.\d+)?$/.test(t)) return -1;
  return t.split(':').reduce(function (a, x) { return a * 60 + parseFloat(x); }, 0);
}
function run(argv) {
  kind = argv[2]; isImage = kind === 'image'; hasTrim = kind === 'video' || kind === 'audio';
  maxFormats = argv[3].split(',');
  for (var i = 5; i < argv.length; i++) specs.push(argv[i].split('|'));
  var app = $.NSApplication.sharedApplication;
  app.setActivationPolicy($.NSApplicationActivationPolicyAccessory);
  app.activateIgnoringOtherApps(true);
  var target = $.KonvertierenTarget.alloc.init;

  var W = 340, LW = 90, X = LW + 6, RH = 30;
  var rows = isImage || kind === 'video' ? 7 : hasTrim ? 6 : 4, H = rows * RH;
  var view = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, W, H));
  function y(r) { return H - RH * (r + 1) + 2; }
  function label(t, x, r, w, right) {
    var l = $.NSTextField.labelWithString(t);
    if (right) l.alignment = $.NSTextAlignmentRight;
    l.frame = $.NSMakeRect(x, y(r) + 4, w, 18);
    view.addSubview(l);
    return l;
  }
  function field(x, r, w, ph) {
    var f = $.NSTextField.alloc.initWithFrame($.NSMakeRect(x, y(r) + 2, w, 22));
    f.placeholderString = ph;
    view.addSubview(f);
    return f;
  }
  function checkbox(t, r) {
    var c = $.NSButton.checkboxWithTitleTargetAction(t, target, 'toggled:');
    c.frame = $.NSMakeRect(X - 2, y(r) + 2, W - X, 22);
    view.addSubview(c);
    return c;
  }

  label('Format:', 0, 0, LW, true);
  fPopup = $.NSPopUpButton.alloc.initWithFramePullsDown($.NSMakeRect(X, y(0), W - X, 26), false);
  for (var k = 0; k < specs.length; k++) fPopup.addItemWithTitle(specs[k][0]);
  fPopup.target = target; fPopup.action = 'formatChanged:';
  view.addSubview(fPopup);

  qText = argv[1] + ':';
  qLabel = label(qText, 0, 1, LW, true);
  qPopup = $.NSPopUpButton.alloc.initWithFramePullsDown($.NSMakeRect(X, y(1), W - X, 26), false);
  view.addSubview(qPopup);

  var r = 2;
  if (isImage) {
    cbSize = checkbox('Bildgröße ändern', r++);
    label('max.', X, r, 34, false);
    wField = field(X + 36, r, 64, 'Breite');
    label('×', X + 104, r, 14, false);
    hField = field(X + 120, r, 64, 'Höhe');
    label('px', X + 190, r++, 30, false);
    cbMeta = checkbox('Metadaten entfernen (Ort, Kamera)', r++);
  }
  if (hasTrim) {
    cbTrim = checkbox('Kürzen', r++);
    fromLabel = label('von', X, r, 30, false);
    fromField = field(X + 32, r, 60, '0:05');
    toLabel = label('bis', X + 98, r, 24, false);
    toField = field(X + 124, r, 60, '0:15');
    var hint = label('Min:Sek', X + 190, r++, 60, false);
    hint.textColor = $.NSColor.secondaryLabelColor;
  }
  if (kind === 'video') cbMute = checkbox('Ohne Ton', r++);
  cbMax = checkbox('Maximale Dateigröße', r++);
  maxField = field(X + 20, r, 70, 'z. B. ' + (isImage ? '500' : '10'));
  unitPopup = $.NSPopUpButton.alloc.initWithFramePullsDown($.NSMakeRect(X + 96, y(r), 70, 26), false);
  unitPopup.addItemWithTitle('KB'); unitPopup.addItemWithTitle('MB');
  unitPopup.selectItemWithTitle(isImage ? 'KB' : 'MB');
  view.addSubview(unitPopup);

  // zuletzt gewähltes Format + Stufe vorauswählen (falls hier angeboten)
  var pre = argv[4].split('|'), fi = 0;
  for (var k2 = 0; k2 < specs.length; k2++) if (specs[k2][0] === pre[0]) fi = k2;
  fPopup.selectItemAtIndex(fi); fill(fi);
  if (pre[1] && specs[fi][0] === pre[0] && specs[fi].indexOf(pre[1]) > 0) qPopup.selectItemWithTitle(pre[1]);
  update();

  var alert = $.NSAlert.alloc.init;
  alert.messageText = 'Datei konvertieren';
  alert.informativeText = argv[0];
  alert.addButtonWithTitle('Konvertieren');
  alert.addButtonWithTitle('Abbrechen').keyEquivalent = '\u001b';
  alert.accessoryView = view;
  win = alert.window;
  win.level = $.NSFloatingWindowLevel;

  while (true) {
    if (alert.runModal != $.NSAlertFirstButtonReturn) return '';
    var err = '', w = '', h = '', maxBytes = '', t0 = '', t1 = '';
    var spec = specs[fPopup.indexOfSelectedItem];
    if (isImage && cbSize.state == 1) {
      var wn = num(wField), hn = num(hField);
      if (wn < 0 || hn < 0 || (wn < 1 && hn < 1) || wn % 1 || hn % 1)
        err = 'Bitte bei „Bildgröße ändern“ eine Breite und/oder Höhe in Pixeln eingeben (ganze Zahl).';
      else { w = wn ? String(wn) : ''; h = hn ? String(hn) : ''; }
    }
    if (!err && hasTrim && cbTrim.state == 1) {
      var a = secs(fromField), b = isStill(spec) ? null : secs(toField);
      if (isStill(spec)) {
        if (a === null || a < 0) err = 'Bitte bei „Bestimmter Zeitpunkt“ eine Zeit eingeben, z. B. 0:05 oder 1:30.';
        else t0 = String(a);
      } else if (a === -1 || b === -1 || (a === null && b === null))
        err = 'Bitte bei „Kürzen“ Start und/oder Ende als Zeit eingeben, z. B. 0:05 bis 0:15.';
      else if (b !== null && b <= (a || 0))
        err = 'Bei „Kürzen“ muss das Ende nach dem Start liegen.';
      else { t0 = a ? String(a) : ''; t1 = b === null ? '' : String(b); }
    }
    if (!err && cbMax.state == 1) {
      var m = num(maxField);
      if (m <= 0) err = 'Bitte bei „Maximale Dateigröße“ eine Zahl eingeben.';
      else maxBytes = String(Math.floor(m * (unitPopup.titleOfSelectedItem.js === 'MB' ? 1048576 : 1024)));
    }
    if (!err) return [fPopup.titleOfSelectedItem.js, qPopup.titleOfSelectedItem.js, w, h, maxBytes, t0, t1,
                      kind === 'video' && cbMute.state == 1 ? '1' : '', isImage && cbMeta.state == 1 ? '1' : ''].join('|');
    alert.informativeText = '⚠️ ' + err + '\n\n' + argv[0];
  }
}
EOF
}

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >>"$LOG"; }

# ---------------------------------------------------------------------------
#  Hilfsfunktionen
# ---------------------------------------------------------------------------
lower_ext() { echo "${1##*.}" | tr '[:upper:]' '[:lower:]'; }

category_of() {
  case "$(lower_ext "$1")" in
    mov|mp4|m4v|mkv|avi|webm|mxf|mts|m2ts|wmv|flv|3gp|mpg|mpeg) echo video ;;
    gif) if is_anim_gif "$1"; then echo video; else echo image; fi ;;
    jpg|jpeg|png|heic|heif|avif|webp|tif|tiff|bmp)              echo image ;;
    mp3|wav|aif|aiff|m4a|aac|flac|ogg|opus|wma|caf)             echo audio ;;
    *)                                                           echo other ;;
  esac
}

# outpath <eingabe> <zusatz> <endung> → freier Dateiname im selben Ordner
outpath() {
  local d b o n
  d="$(dirname "$1")"
  b="$(basename "$1")"; b="${b%.*}"
  o="$d/$b$2.$3"; n=2
  while [ -e "$o" ]; do o="$d/$b$2 $n.$3"; n=$((n + 1)); done
  echo "$o"
}

ff() {
  rm -f "$TMP/progress"
  "$FFMPEG" -hide_banner -nostdin -loglevel error -y -progress "$TMP/progress" -stats_period 0.5 "$@" 2>>"$LOG"
}

# probe <datei> → CUR_DUR (Sekunden) und TONEMAP (Filter-Zusatz bei HDR-Videos)
# iPhone-Videos sind meist HDR (HLG/Dolby Vision). Ohne Tonemapping sehen sie
# als normales MP4/GIF blass aus. npl=203 (HLG) kam Apples eigener Umwandlung
# im Test am nächsten.
probe() {
  local info vline
  info="$("$FFMPEG" -hide_banner -nostdin -i "$1" 2>&1)"
  CUR_DUR="$(echo "$info" | awk -F'[:, ]+' '/Duration:/ { printf "%.2f", $3*3600 + $4*60 + $5; exit }')"
  CUR_DUR="${CUR_DUR:-0}"
  vline="$(echo "$info" | grep -m1 'Video:')"
  # Farbraum angegeben? Nur dann darf der ProRes-Chip ran – ohne Angabe verfälscht er die Farben
  case "$vline" in *bt709*|*bt2020*|*smpte170m*|*bt470bg*|*smpte240m*) COLOR_TAGGED=1 ;; *) COLOR_TAGGED="" ;; esac
  TONEMAP=""
  case "$vline" in
    *arib-std-b67*) TONEMAP=",zscale=tin=arib-std-b67:min=bt2020nc:pin=bt2020:rin=tv:t=linear:npl=203" ;;
    *smpte2084*)    TONEMAP=",zscale=tin=smpte2084:min=bt2020nc:pin=bt2020:rin=tv:t=linear:npl=100" ;;
  esac
  [ -n "$TONEMAP" ] && TONEMAP="$TONEMAP,format=gbrpf32le,zscale=p=bt709,tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,format=yuv420p"
  return 0
}
SDR_TAGS="-color_primaries bt709 -color_trc bt709 -colorspace bt709"

# animiertes GIF? (mehr als ein Bild) → wird wie ein Video behandelt
is_anim_gif() {
  [ -x "$FFMPEG" ] || return 1
  local n
  n="$("$FFMPEG" -hide_banner -nostdin -i "$1" -map 0:v:0 -c copy -f null - 2>&1 | tr '\r' '\n' | awk '/frame=/ { sub(/.*frame= */, ""); n = $1 } END { print n + 0 }')"
  [ "$n" -gt 1 ]
}

need_ffmpeg() {
  if [ ! -x "$FFMPEG" ]; then
    alert "ffmpeg fehlt. Bitte „Konvertieren“ neu installieren."
    exit 1
  fi
}

fsize()    { stat -f %z "$1" 2>/dev/null || echo 0; }
human()    { awk -v b="$1" 'BEGIN { if (b >= 1048576) printf "%.1f MB", b/1048576; else printf "%d KB", (b+1023)/1024 }' | tr . ,; }
fits()     { [ -z "$MAXB" ] || [ "$(fsize "$1")" -le "$MAXB" ]; }

# kbit/s, die für MAXB bei dieser Dauer höchstens drin sind (mit Sicherheitspuffer)
budget_kbps() { awk -v b="$MAXB" -v d="$1" -v p="$2" 'BEGIN { if (d <= 0) print 0; else printf "%d", b * 8 / 1000 / d * p }'; }
# nächstkleinere übliche Audio-Bitrate ≤ $1 (0, wenn selbst 32 zu viel ist)
snap_audio() { for r in 320 256 224 192 160 128 112 96 80 64 56 48 40 32; do [ "$1" -ge $r ] && { echo $r; return; }; done; echo 0; }

# Rückgabewerte der Konverter: 0 = ok, 2 = fertig, aber über der max. Dateigröße, sonst Fehler

# ---------------------------------------------------------------------------
#  Video  (<eingabe> <ausgabe> <parameter …>)
# ---------------------------------------------------------------------------
EVEN='scale=trunc(iw/2)*2:trunc(ih/2)*2,setsar=1'
# fit <max. lange Seite> → ffmpeg-Filter, verkleinert nur (0 = Originalgröße)
fit() {
  if [ "$1" -gt 0 ]; then
    echo "scale='min($1,iw)':'min($1,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2,setsar=1"
  else echo "$EVEN"; fi
}

v_mp4() {   # $3 = max. lange Seite, $4 = CRF
  local tags=""; [ -n "$TONEMAP" ] && tags="$SDR_TAGS"
  if [ -z "$MAXB" ]; then
    # Originalgröße: Hardware-Encoder des Macs (gemessen: gleiche Qualität, ~2× schneller,
    # ~halb so groß). Nur mit Farbraum-Angabe (wie bei ProRes); sonst/bei Fehler x264
    if [ "$3" -eq 0 ] && [ -n "$COLOR_TAGGED" ] && [ -z "$KONVERTIEREN_OHNE_HW" ]; then
      ff $HWDEC $TRIM -i "$1" -map 0:v:0 "${AMAP[@]}" -vf "$(fit "$3")$TONEMAP" -c:v h264_videotoolbox -q:v 70 \
         -pix_fmt yuv420p $tags -c:a aac -b:a 192k -movflags +faststart "$2" && return 0
      cancelled && return 1
      log "  H.264-Hardware nicht verfügbar → Software"
    fi
    ff $HWDEC $TRIM -i "$1" -map 0:v:0 "${AMAP[@]}" -vf "$(fit "$3")$TONEMAP" -c:v libx264 -preset faster -crf "$4" \
       -pix_fmt yuv420p $tags -c:a aac -b:a 192k -movflags +faststart "$2"
    return
  fi
  # Zielgröße: CRF-Qualität, aber Bitrate nach oben begrenzt; bei Bedarf enger
  local d total ak vk try
  d="$CUR_DUR"
  total="$(budget_kbps "$d" 0.92)"
  if [ "$total" -le 0 ]; then   # Dauer unbekannt → ohne Zielgröße
    log "  Dauer unbekannt, ignoriere max. Dateigröße"; local MAXB=""; v_mp4 "$@"; return
  fi
  ak=128; [ "$total" -lt 800 ] && ak=64
  vk=$((total - ak))
  [ "$vk" -lt 60 ] && vk=60
  for try in 1 2 3 4; do
    log "  Ziel $(human "$MAXB"): Video max. ${vk} kbit/s, Ton ${ak} kbit/s"
    [ "$try" -gt 1 ] && set_status "$CUR_TEXT – noch etwas kleiner (Versuch $try)"
    ff $HWDEC $TRIM -i "$1" -map 0:v:0 "${AMAP[@]}" -vf "$(fit "$3")$TONEMAP" -c:v libx264 -preset faster -crf "$4" \
       -maxrate "${vk}k" -bufsize "$((vk * 2))k" -pix_fmt yuv420p $tags -c:a aac -b:a "${ak}k" \
       -movflags +faststart "$2" || return 1
    fits "$2" && return 0
    vk=$((vk * 3 / 4)); [ "$vk" -lt 60 ] && return 2
  done
  return 2
}
# ProRes über den ProRes-Chip des Macs (3–6× schneller, gleiches Format, HDR bleibt).
# Nur wenn das Video seinen Farbraum angibt (ohne Angabe rechnet der Chip die Farben falsch um);
# sonst oder wenn es nicht klappt (z. B. Intel-Mac) wie bisher per Software
v_prores() {
  if [ -n "$COLOR_TAGGED" ] && [ -z "$KONVERTIEREN_OHNE_HW" ]; then   # Test-Schalter: Software erzwingen
    ff $HWDEC $TRIM -i "$1" -map 0:v:0 "${AMAP[@]}" -c:v prores_videotoolbox -profile:v "$3" -pix_fmt p210le \
       -c:a pcm_s24le "$2" && return 0
    cancelled && return 1
    log "  ProRes-Hardware nicht verfügbar → Software"
  fi
  ff $HWDEC $TRIM -i "$1" -map 0:v:0 "${AMAP[@]}" -c:v prores_ks -profile:v "$3" -pix_fmt yuv422p10le -c:a pcm_s24le "$2"
}
v_gif() {   # $3 = lange Seite (gerade, nur verkleinern); bei max. Dateigröße schrittweise kleiner
  local w="$3"
  while :; do
    ff $HWDEC $TRIM -i "$1" -vf "fps=15,scale='if(gte(iw,ih),trunc(min($w,iw)/2)*2,-2)':'if(gte(iw,ih),-2,trunc(min($w,ih)/2)*2)':flags=lanczos,setsar=1$TONEMAP,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4" -loop 0 "$2" || return 1
    fits "$2" && return 0
    w=$((w * 4 / 5)); [ "$w" -lt 80 ] && return 2
    log "  zu groß → GIF ${w} px (lange Seite)"
    set_status "$CUR_TEXT – noch etwas kleiner (${w} px)"
  done
}
# v_still <eingabe> <ausgabe> <jpg|png> – ein Bild aus dem Video (Zeitpunkt: STILL_AT
# in Sekunden oder „end“); danach wie ein normales Bild (Qualität, max. Dateigröße)
v_still() {
  local png="$TMP/standbild.png" seek one=""
  rm -f "$png"
  # Ende: letzte Viertelsekunde lesen und das letzte Bild behalten. Sonst genau ein Bild –
  # ohne „-frames:v 1“ rechnet ffmpeg den ganzen Rest des Videos mit (sehr langsam bei HDR)
  if [ "$STILL_AT" = end ]; then seek="-sseof -0.25"; else seek="-ss $STILL_AT"; one="-frames:v 1"; fi
  local vf=(); [ -n "$TONEMAP" ] && vf=(-vf "$EVEN$TONEMAP")   # HDR → normale Farben (braucht gerade Maße)
  ff $HWDEC $seek -i "$1" -map 0:v:0 "${vf[@]}" $one -update 1 "$png" || return 1
  [ -s "$png" ] || return 1
  img_convert "$3" "$png" "$2" 0 0
}

# ---------------------------------------------------------------------------
#  Audio  (<eingabe> <ausgabe> <kbit/s bzw. bit>)
# ---------------------------------------------------------------------------
# a_lossy <codec-optionen …> – gemeinsame Logik für MP3/M4A/AAC inkl. Zielgröße
a_lossy() {
  local src="$1" out="$2" kb="$3"; shift 3
  if [ -n "$MAXB" ]; then
    local b; b="$(snap_audio "$(budget_kbps "$CUR_DUR" 0.95)")"
    [ "$b" -lt "$kb" ] && kb="$b"
    [ "$kb" -lt 32 ] && kb=32
  fi
  while :; do
    ff $TRIM -i "$src" -vn -map 0:a:0 "$@" -b:a "${kb}k" "$out" || return 1
    fits "$out" && return 0
    [ "$kb" -le 32 ] && return 2
    kb="$(snap_audio $((kb - 1)))"
    set_status "$CUR_TEXT – noch etwas kleiner (${kb} kbit/s)"
  done
}
a_mp3() { a_lossy "$1" "$2" "$3" -c:a libmp3lame; }
a_m4a() { a_lossy "$1" "$2" "$3" -c:a aac -movflags +faststart; }
a_aac() { a_lossy "$1" "$2" "$3" -c:a aac -f adts; }
a_wav() { ff $TRIM -i "$1" -vn -map 0:a:0 -c:a "pcm_s${3}le" "$2"; }

# ---------------------------------------------------------------------------
#  Bilder  – macOS-eigenes „sips“ liest HEIC, AVIF, WebP, TIFF … nativ.
#  Fällt auf ffmpeg zurück, falls sips scheitert.
# ---------------------------------------------------------------------------
# img_info <datei> → „Breite Höhe Drehung“ der gespeicherten Pixel. Über ImageIO,
# weil sips bei HEIC die Drehung (EXIF-Orientation) nicht liefert. Mit Zwischenspeicher.
INFO_FILE=""; INFO_VAL=""
img_info() {
  if [ "$1" != "$INFO_FILE" ]; then
    INFO_FILE="$1"
    INFO_VAL="$(osascript -l JavaScript - "$1" 2>/dev/null <<'EOF'
ObjC.import('ImageIO'); ObjC.import('Foundation');
function run(a) {
  var s = $.CGImageSourceCreateWithURL($.NSURL.fileURLWithPath(a[0]), null);
  if (!s) return '0 0 1';
  var p = ObjC.castRefToObject($.CGImageSourceCopyPropertiesAtIndex(s, 0, null));
  if (!p || !p.objectForKey) return '0 0 1';
  function n(k) { var v = p.objectForKey(k); return (v && !v.isNil()) ? v.intValue : 0; }
  return n('PixelWidth') + ' ' + n('PixelHeight') + ' ' + (n('Orientation') || 1);
}
EOF
)"
  fi
  echo "${INFO_VAL:-0 0 1}"
}
# img_dims <datei> → „Breite Höhe“ so, wie das Bild angezeigt wird
img_dims() {
  img_info "$1" | awk '{ if ($3 >= 5 && $3 <= 8) print $2, $1; else print $1, $2 }'
}
# strip_meta <eingabe> <ausgabe.png> – Bild ohne Metadaten (GPS, Kamera, Datum …);
# die Drehung wird in die Pixel übernommen, Farbprofil bleibt
strip_meta() {
  osascript -l JavaScript - "$1" "$2" 2>>"$LOG" <<'EOF' | grep -q OK
ObjC.import('ImageIO'); ObjC.import('Foundation');
function run(a) {
  var src = $.CGImageSourceCreateWithURL($.NSURL.fileURLWithPath(a[0]), null);
  if (!src) return 'FEHLER';
  var p = ObjC.castRefToObject($.CGImageSourceCopyPropertiesAtIndex(src, 0, null));
  var w = p.objectForKey('PixelWidth').intValue, h = p.objectForKey('PixelHeight').intValue;
  var o = $.NSMutableDictionary.dictionary;
  o.setObjectForKey($.NSNumber.numberWithBool(true), 'kCGImageSourceCreateThumbnailWithTransform');
  o.setObjectForKey($.NSNumber.numberWithBool(true), 'kCGImageSourceCreateThumbnailFromImageAlways');
  o.setObjectForKey($.NSNumber.numberWithInt(Math.max(w, h)), 'kCGImageSourceThumbnailMaxPixelSize');
  var img = $.CGImageSourceCreateThumbnailAtIndex(src, 0, o);
  if (!img) return 'FEHLER';
  var dest = $.CGImageDestinationCreateWithURL($.NSURL.fileURLWithPath(a[1]), $('public.png'), 1, null);
  $.CGImageDestinationAddImage(dest, img, null);
  return $.CGImageDestinationFinalize(dest) ? 'OK' : 'FEHLER';
}
EOF
}
# fit_box <w> <h> <max. Breite> <max. Höhe> → neue Größe (0 = keine Grenze), nur verkleinern
fit_box() {
  awk -v w="$1" -v h="$2" -v bw="$3" -v bh="$4" 'BEGIN {
    s = 1
    if (bw > 0 && w * s > bw) s = bw / w
    if (bh > 0 && h * s > bh) s = bh / h
    nw = int(w * s + 0.5); nh = int(h * s + 0.5)
    if (nw < 1) nw = 1; if (nh < 1) nh = 1
    print nw, nh }'
}
# i_make <jpg|png|webp> <eingabe> <ausgabe> <w> <h> <qualität> [resize]
# w/h = angezeigte Zielgröße; resize=1 nur wenn verkleinert werden soll
i_make() {
  local fmt="$1" src="$2" out="$3" w="$4" h="$5" q="$6" rs="$7" rz="" o
  if [ "$rs" = 1 ]; then
    # sips -z arbeitet auf den gespeicherten Pixeln → bei gedrehten Fotos tauschen
    o="$(img_info "$src" | awk '{ print $3 }')"
    case "$o" in 5|6|7|8) rz="-z $w $h" ;; *) rz="-z $h $w" ;; esac
  fi
  local vf=""; [ "$rs" = 1 ] && vf="-vf scale=$w:$h"
  case "$fmt" in
    jpg)
      sips -s format jpeg -s formatOptions "$q" $rz "$src" --out "$out" >>"$LOG" 2>&1 && return 0
      [ -x "$FFMPEG" ] && ff -i "$src" -frames:v 1 $vf -q:v $(( (100 - q) / 4 + 2 )) "$out" ;;
    png)
      sips -s format png $rz "$src" --out "$out" >>"$LOG" 2>&1 && return 0
      [ -x "$FFMPEG" ] && ff -i "$src" -frames:v 1 $vf "$out" ;;
    webp)   # aus der sRGB-Zwischendatei von webp_prep (ffmpeg dreht und verkleinert selbst)
      ff -i "${WEBP_SRC:-$src}" -frames:v 1 $vf -c:v libwebp -quality "$q" "$out" ;;
  esac
}
# webp_prep <eingabe> – einmal pro Bild eine PNG-Zwischendatei in sRGB (WebP kennt hier
# kein Farbprofil; ohne Umwandlung sehen iPhone-/P3-Fotos blass aus). Setzt WEBP_SRC.
SRGB="/System/Library/ColorSync/Profiles/sRGB Profile.icc"
webp_prep() {
  WEBP_SRC="$TMP/zwischenschritt.png"; rm -f "$WEBP_SRC"
  if [ -f "$SRGB" ]; then sips -s format png -m "$SRGB" "$1" --out "$WEBP_SRC" >>"$LOG" 2>&1 && return
  else sips -s format png "$1" --out "$WEBP_SRC" >>"$LOG" 2>&1 && return; fi
  WEBP_SRC="$1"   # sips kann die Datei nicht lesen → ffmpeg direkt
}
# img_convert <fmt> <eingabe> <ausgabe> <max. Breite> <max. Höhe>
# Setzt IMG_W/IMG_H auf die Größe des Ergebnisses.
img_convert() {
  local fmt="$1" src="$2" out="$3" bw="$4" bh="$5" ow oh w h rs f q qs hi
  read -r ow oh <<EOT
$(img_dims "$src")
EOT
  ow="${ow:-0}"; oh="${oh:-0}"
  read -r w h <<EOT
$(fit_box "$ow" "$oh" "$bw" "$bh")
EOT
  [ "$ow" -gt 0 ] && { [ "$w" -ne "$ow" ] || [ "$h" -ne "$oh" ]; } && rs=1
  IMG_W="$w"; IMG_H="$h"
  case "$fmt" in jpg) q=90 ;; webp) q=85 ;; *) q=0 ;; esac
  WEBP_SRC=""; [ "$fmt" = webp ] && webp_prep "$src"
  i_make "$fmt" "$src" "$out" "$w" "$h" "$q" "$rs" || return 1
  fits "$out" && return 0
  [ "$ow" -gt 0 ] || return 2
  # Zielgröße: Qualität nur leicht senken (80/70 – ist das Ziel weit weg, gleich 70),
  # dann verkleinern. Wie stark, wird aus dem letzten Ergebnis geschätzt (Dateigröße
  # wächst etwa mit der Pixelzahl) – statt vieler kleiner Schritte meist 1–2 Versuche.
  local last; last="$(fsize "$out")"
  case "$fmt" in
    jpg|webp) if [ "$last" -gt $((MAXB * 3 / 2)) ]; then qs="70"; else qs="80 70"; fi ;;
    *) qs="" ;;
  esac
  for q in $qs; do
    i_make "$fmt" "$src" "$out" "$IMG_W" "$IMG_H" "$q" "$rs" || return 1
    fits "$out" && { log "  Ziel erreicht: ${IMG_W}x${IMG_H}, Qualität $q"; return 0; }
    last="$(fsize "$out")"
  done
  f=1000; hi=1000   # Promille der Ausgangsgröße; hi = kleinste Größe, die noch zu groß war
  while :; do
    f="$(awk -v f="$f" -v s="$last" -v t="$MAXB" 'BEGIN { n = f * sqrt(t / s) * 0.97; if (n > f * 0.9) n = f * 0.9; printf "%d", n }')"
    read -r IMG_W IMG_H <<EOT
$(fit_box "$w" "$h" $((w * f / 1000)) 0)
EOT
    rs=1
    [ "$IMG_W" -lt 16 ] || [ "$IMG_H" -lt 16 ] && return 2
    log "  zu groß ($(human "$last")) → ${IMG_W}x${IMG_H}"
    i_make "$fmt" "$src" "$out" "$IMG_W" "$IMG_H" "$q" "$rs" || return 1
    last="$(fsize "$out")"
    fits "$out" && break
    hi="$f"
  done
  # Deutlich unter dem Ziel gelandet (bei sehr detailreichen Bildern schrumpft die Datei stärker
  # als die Pixelzahl)? Bis zu 2× zwischen „passt“ und „zu groß“ nachbessern – kleine Bilder sind schnell
  local lo="$f" lw="$IMG_W" lh="$IMG_H" c r
  for r in 1 2; do
    [ "$last" -ge $((MAXB * 8 / 10)) ] && break
    c="$(awk -v lo="$lo" -v hi="$hi" -v s="$last" -v t="$MAXB" 'BEGIN { e = lo * sqrt(t / s) * 0.97; m = (lo + hi) / 2; printf "%d", (e < m ? e : m) }')"
    [ "$c" -le $((lo + 10)) ] && break
    cp "$out" "$out.ok"
    read -r IMG_W IMG_H <<EOT
$(fit_box "$w" "$h" $((w * c / 1000)) 0)
EOT
    if i_make "$fmt" "$src" "$out" "$IMG_W" "$IMG_H" "$q" 1 && fits "$out"; then
      lo="$c"; lw="$IMG_W"; lh="$IMG_H"; last="$(fsize "$out")"; rm -f "$out.ok"
    else
      hi="$c"; mv "$out.ok" "$out"; IMG_W="$lw"; IMG_H="$lh"
    fi
  done
  log "  Ziel erreicht: ${IMG_W}x${IMG_H}, Qualität $q ($(human "$(fsize "$out")"))"
  return 0
}

# ---------------------------------------------------------------------------
#  Ablauf
# ---------------------------------------------------------------------------
[ $# -eq 0 ] && exit 0

cat=""; same_ext=""; first=1
for f in "$@"; do
  if [ ! -f "$f" ]; then
    alert "„$(basename "$f")“ ist keine Datei. Bitte Bilder, Videos oder Audiodateien auswählen."
    exit 0
  fi
  c="$(category_of "$f")"
  if [ "$c" = other ]; then
    alert "„$(basename "$f")“ kann ich nicht konvertieren. Unterstützt werden Bilder, Videos und Audiodateien."
    exit 0
  fi
  e="$(lower_ext "$f")"; [ "$e" = jpeg ] && e=jpg
  if [ $first -eq 1 ]; then cat="$c"; same_ext="$e"; first=0
  else
    [ "$c" != "$cat" ] && { alert "Bitte nur eine Art von Dateien gleichzeitig auswählen – also nur Bilder, nur Videos oder nur Audio."; exit 0; }
    [ "$e" != "$same_ext" ] && same_ext=""
  fi
done

if [ $# -eq 1 ]; then prompt="In welches Format soll „$(basename "$1")“?"
else prompt="In welches Format sollen die $# Dateien?"; fi

# Menü: „Format|Stufe|Stufe…“ – die erste Stufe ist jeweils vorausgewählt
MP3Q="320 kbit/s|192 kbit/s|128 kbit/s"
AACQ="256 kbit/s|128 kbit/s"
WAVQ="24 bit|16 bit"
SIZES="Originalgröße|Groß (2560 px)|Mittel (1920 px)|Klein (1080 px)"
STILLQ="Mitte|Anfang|Ende"   # Standbild aus einem Video
MAXOK="MP4,GIF,MP3,M4A,AAC,JPG,PNG,WebP"   # Formate mit „Maximale Dateigröße“
opts=(); kind=other
case "$cat" in
  video)
    qlabel="Qualität"; kind=video
    # Animierte GIFs: nach MP4 oder als kleineres GIF
    # MP4 → MP4 auch in Originalgröße (zum Kürzen / Ton entfernen)
    opts+=("MP4|Originalgröße|1080p|720p|360p")
    if [ "$same_ext" = gif ]; then opts+=("GIF|640 px|480 px|320 px")
    else opts+=("MOV|ProRes 422|ProRes 422 HQ|ProRes 422 LT" "GIF|640 px|480 px|320 px" "MP3|$MP3Q" "WAV|$WAVQ"); fi
    opts+=("JPG|$STILLQ" "PNG|$STILLQ") ;;   # Standbild
  # Bilder und Audio: auch das eigene Format (z. B. JPG → JPG zum Komprimieren,
  # Verkleinern oder Metadaten entfernen; MP3 → MP3 mit kleinerer Bitrate)
  image)
    qlabel="Größe"; kind=image
    opts+=("JPG|$SIZES" "PNG|$SIZES" "WebP|$SIZES") ;;
  audio)
    qlabel="Qualität"; kind=audio
    opts+=("MP3|$MP3Q" "WAV|$WAVQ" "M4A|$AACQ" "AAC|$AACQ") ;;
esac

# Letzte Auswahl je Dateiart merken (Format + Stufe) und beim nächsten Mal vorauswählen
LAST="$DIR/letzte_auswahl_$kind"
last="$(head -1 "$LAST" 2>/dev/null)"
choice="$(choose "$prompt" "$qlabel" "$kind" "$MAXOK" "$last" "${opts[@]}")"
[ -z "$choice" ] && exit 0
IFS='|' read -r fmt q CW CH MAXB TSTART TEND MUTE META <<EOF
$choice
EOF
log "AUSWAHL (v$VERSION): $choice"
printf '%s|%s\n' "$fmt" "$q" >"$LAST" 2>/dev/null

# Stufe → Parameter (p1/p2) und Zusatz im Dateinamen
p1=0; p2=""; suffix=""
case "$q" in
  Originalgröße)  p1=0 ;;
  1080p)          p1=1920; suffix="_1080p" ;;
  720p)           p1=1280; suffix="_720p" ;;
  360p)           p1=640;  suffix="_360p" ;;
  "ProRes 422")    p1=2; suffix="_prores" ;;
  "ProRes 422 HQ") p1=3; suffix="_prores_hq" ;;
  "ProRes 422 LT") p1=1; suffix="_prores_lt" ;;
  *" px)")        p1="${q##*(}"; p1="${p1%% px)}" ;;   # Bildgrößen
  *" px")         p1="${q%% px}" ;;                     # GIF-Breite
  *" kbit/s")     p1="${q%% kbit/s}" ;;
  Mitte|Anfang|Ende) p1=0 ;;                              # Standbild
  *" bit")        p1="${q%% bit}" ;;
  *) exit 0 ;;
esac
case "$cat:$fmt" in
  video:MP4) fn=v_mp4; ext=mp4
             case "$p1" in 0) p2=18 ;; 1920) p2=21 ;; 1280) p2=26 ;; *) p2=28 ;; esac ;;
  video:MOV) fn=v_prores; ext=mov ;;
  video:GIF) fn=v_gif;    ext=gif ;;
  video:JPG) fn=v_still;  ext=jpg ;;
  video:PNG) fn=v_still;  ext=png ;;
  *:MP3)     fn=a_mp3;    ext=mp3 ;;
  *:WAV)     fn=a_wav;    ext=wav ;;
  *:M4A)     fn=a_m4a;    ext=m4a ;;
  *:AAC)     fn=a_aac;    ext=aac ;;
  image:JPG) fn=img;      ext=jpg ;;
  image:PNG) fn=img;      ext=png ;;
  image:WebP) fn=img;     ext=webp ;;
  *) exit 0 ;;
esac
case ",$MAXOK," in *",$fmt,"*) ;; *) MAXB="" ;; esac

# Bilder: eigene Größe (Breite × Höhe) oder Stufe (lange Seite)
if [ "$fn" = img ]; then
  if [ -n "$CW$CH" ]; then BW="${CW:-0}"; BH="${CH:-0}"; else BW="$p1"; BH="$p1"; fi
fi

[ "$cat" = image ] && [ "$ext" != webp ] || need_ffmpeg
# Ton: normal die erste Tonspur (falls vorhanden), „Ohne Ton“ → keine
AMAP=(-map '0:a:0?'); [ -n "$MUTE" ] && AMAP=(-an)
[ "$fn" = v_still ] && [ -n "$TSTART" ] && TEND=""
# Zusatz im Dateinamen fürs Kürzen / ohne Ton
extra=""
[ "$fn" != v_still ] && [ -n "$TSTART$TEND" ] && extra="_gekürzt"
[ -n "$MUTE" ] && extra="${extra}_ohne_ton"
# mm-ss für Dateinamen
mmss() { awk -v t="$1" 'BEGIN { t = int(t + 0.5); printf "%d-%02d", t / 60, t % 60 }'; }
# Sekunden lesbar: 75 → „1:15“
hms() { awk -v t="$1" 'BEGIN { t = int(t + 0.5); printf "%d:%02d", t / 60, t % 60 }'; }
gt() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }   # a > b (Kommazahlen)

# img_one <eingabe> <ergebnis> → setzt RC, SFX, REASON (ein Bild konvertieren)
img_one() {
  local src="$1" res="$2" isrc="$1" dw dh
  RC=1; SFX=""; REASON=""; IMG_W=""; IMG_H=""
  if [ -n "$META" ]; then
    isrc="$TMP/ohne_metadaten.png"; rm -f "$isrc"
    strip_meta "$src" "$isrc" || isrc=""
  fi
  if [ -z "$isrc" ]; then REASON="$(basename "$src") – Metadaten ließen sich nicht entfernen"; return; fi
  img_convert "$ext" "$isrc" "$res" "$BW" "$BH"; RC=$?
  read -r dw dh <<EOT
$(img_dims "$isrc")
EOT
  [ -n "$IMG_W" ] && { [ "$IMG_W" != "$dw" ] || [ "$IMG_H" != "$dh" ]; } && SFX="_${IMG_W}x${IMG_H}"
}
# img_job <nr> <eingabe> – läuft im Hintergrund mit eigenem Temp-Ordner, Ergebnis in job<nr>/fertig
img_job() {
  trap - EXIT                      # sonst würde der Hintergrund-Prozess beim Ende $TMP löschen
  local J="$TMP/job$1"; mkdir -p "$J"; TMP="$J"
  log "START $fmt/$q ${CW:+B=$CW }${CH:+H=$CH }${MAXB:+max=$MAXB }${META:+ohne-Metadaten }: $2"
  img_one "$2" "$J/ergebnis.$ext"
  printf '%s\n%s\n%s\n' "$RC" "$SFX" "$REASON" >"$J/fertig.tmp" && mv "$J/fertig.tmp" "$J/fertig"
}
# collect <eingabe> <ergebnis> <rc> <zusatz> <grund> – Ergebnis neben das Original legen
collect() {
  local src="$1" res="$2" rc="$3" sfx="$4" reason="$5"
  if { [ "$rc" -eq 0 ] || [ "$rc" -eq 2 ]; } && [ -s "$res" ]; then
    out="$(outpath "$src" "$sfx" "$ext")"
    mv "$res" "$out"; outs+=("$out")
    ok=$((ok + 1)); log "OK → $out ($(human "$(fsize "$out")"))"
    [ "$rc" -eq 2 ] && toobig="$toobig
• $(basename "$out") – $(human "$(fsize "$out")")"
  else
    failed="$failed
• ${reason:-$(basename "$src")}"; log "FEHLER${reason:+: $reason}"
  fi
}

ok=0; failed=""; toobig=""; DONE=0; TOTAL=$#; CUR_DUR=0; TONEMAP=""; outs=()
set_status "Konvertiere …"
progress_ui >/dev/null 2>>"$LOG" &
UIPID=$!
disown "$UIPID" 2>/dev/null

if [ "$fn" = img ] && [ $# -gt 1 ]; then
  # Mehrere Bilder: mehrere gleichzeitig (so viele, wie der Mac Kerne hat, max. 8) – ca. 5× schneller
  njobs="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"; [ "$njobs" -gt 8 ] && njobs=8
  CUR_TEXT="Konvertiere $# Bilder nach $fmt …"; set_status "$CUR_TEXT"
  count_done() { DONE=$(ls "$TMP"/job*/fertig 2>/dev/null | wc -l | tr -d ' '); set_status "$CUR_TEXT"; }
  n=0
  for src in "$@"; do
    while [ "$(jobs -rp | wc -l)" -ge "$njobs" ] && ! cancelled; do count_done; sleep 0.1; done
    cancelled && break
    n=$((n + 1)); img_job "$n" "$src" &
  done
  while [ -n "$(jobs -rp)" ] && ! cancelled; do count_done; sleep 0.1; done
  if cancelled; then   # laufende Bilder beenden; fertige werden trotzdem gespeichert
    # erst den Auftrag beenden, dann seine Helfer (sips …) – umgekehrt könnte er noch auf ffmpeg ausweichen
    for p in $(jobs -rp); do kids="$(pgrep -P "$p")"; kill -KILL "$p" $kids 2>/dev/null; done
    log "ABGEBROCHEN"
  fi
  wait 2>/dev/null
  n=0
  for src in "$@"; do
    n=$((n + 1)); J="$TMP/job$n"
    [ -f "$J/fertig" ] || continue
    { read -r rc; read -r sfx; read -r reason; } <"$J/fertig"
    collect "$src" "$J/ergebnis.$ext" "$rc" "$sfx" "$reason"
  done
  set -- # Schleife unten überspringen
fi

for src in "$@"; do
  res="$TMP/ergebnis.$ext"; rm -f "$res"
  CUR_DUR=0; TONEMAP=""; TRIM=""; reason=""; HWDEC=""
  # Videos über die Hardware des Macs dekodieren (ffmpeg fällt bei Bedarf selbst auf Software zurück)
  [ "$cat" = video ] && [ "$(lower_ext "$src")" != gif ] && HWDEC="-hwaccel videotoolbox"
  [ "$fn" = img ] || probe "$src"
  CUR_TEXT="Konvertiere „$(basename "$src")“ nach $fmt …"
  set_status "$CUR_TEXT"
  log "START $fmt/$q ${CW:+B=$CW }${CH:+H=$CH }${MAXB:+max=$MAXB }${TSTART:+von=$TSTART }${TEND:+bis=$TEND }${MUTE:+ohne-Ton }${META:+ohne-Metadaten }${TONEMAP:+HDR→SDR }: $src"
  # Kürzen bzw. Zeitpunkt prüfen (Video ist evtl. kürzer als eingegeben)
  if [ -n "$TSTART" ] && gt "$CUR_DUR" 0 && ! gt "$CUR_DUR" "$TSTART"; then
    reason="$(basename "$src") – der Zeitpunkt $(hms "$TSTART") liegt hinter dem Ende (Länge $(hms "$CUR_DUR"))"
  elif [ "$fn" = v_still ]; then
    case "$q" in Anfang) STILL_AT=0 ;; Ende) STILL_AT=end ;; *) STILL_AT="$(awk -v d="$CUR_DUR" 'BEGIN { printf "%.2f", d / 2 }')" ;; esac
    [ -n "$TSTART" ] && STILL_AT="$TSTART"
    CUR_DUR=0
  elif [ -n "$TSTART$TEND" ]; then
    TRIM="-ss ${TSTART:-0}"
    e="$CUR_DUR"
    if [ -n "$TEND" ] && { ! gt "$CUR_DUR" 0 || gt "$CUR_DUR" "$TEND"; }; then TRIM="$TRIM -to $TEND"; e="$TEND"; fi
    CUR_DUR="$(awk -v e="$e" -v s="${TSTART:-0}" 'BEGIN { d = e - s; printf "%.2f", (d > 0 ? d : 0) }')"
    set_status "$CUR_TEXT"
  fi
  isrc="$src"
  if [ -n "$reason" ]; then rc=1
  elif [ "$fn" = img ]; then
    img_one "$src" "$res"; rc=$RC; sfx="$SFX"; reason="$REASON"
  elif [ "$fn" = v_still ]; then
    v_still "$src" "$res" "$ext"; rc=$?
    if [ "$STILL_AT" = end ]; then sfx="_bild_ende"; else sfx="_bild_$(mmss "$STILL_AT")"; fi
  else
    $fn "$src" "$res" $p1 $p2; rc=$?
    sfx="$suffix"
    [ "$ext" = gif ] && [ "$(lower_ext "$src")" = gif ] && sfx="_${p1}px"   # GIF → kleineres GIF
    sfx="$sfx$extra"
  fi
  if cancelled; then log "ABGEBROCHEN"; break; fi
  DONE=$((DONE + 1))
  collect "$src" "$res" "$rc" "$sfx" "$reason"
done

kill "$UIPID" 2>/dev/null; UIPID=""

# Ergebnisse im Finder markieren (ohne Rückfrage: NSWorkspace braucht keine Automations-Erlaubnis)
if [ $ok -gt 0 ] && [ -z "$KONVERTIEREN_AUSWAHL" ]; then
  # Liste als NSArray bauen (ein JS-Array kommt bei NSWorkspace nicht an → Finder markierte das Original)
  osascript -l JavaScript - "${outs[@]}" >/dev/null 2>&1 <<'EOF'
ObjC.import('AppKit');
function run(a) {
  var u = $.NSMutableArray.array;
  a.forEach(function (p) { u.addObject($.NSURL.fileURLWithPath(p)); });
  $.NSWorkspace.sharedWorkspace.activateFileViewerSelectingURLs(u);
}
EOF
fi

if cancelled; then
  if [ $ok -gt 0 ]; then notify "Abgebrochen – $ok von $TOTAL Dateien sind fertig."
  else notify "Abgebrochen."; fi
elif [ -n "$failed" ]; then
  tip=""
  [ "$cat" = video ] && { [ "$fmt" = MP3 ] || [ "$fmt" = WAV ]; } && tip="
Vielleicht hat das Video keinen Ton."
  alert "Das hat nicht geklappt:$failed
$tip
Details stehen in ~/Library/Logs/Konvertieren.log"
elif [ -n "$toobig" ]; then
  alert "Fertig – aber so klein wie gewünscht ($(human "$MAXB")) ging es nicht ganz:$toobig

Die Datei wurde trotzdem gespeichert."
elif [ $ok -eq 1 ]; then notify "Fertig: $(basename "$out")"
else notify "Fertig: $ok Dateien konvertiert"; fi
