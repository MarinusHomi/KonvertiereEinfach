#!/bin/bash
# Automatische Tests für „Datei konvertieren“ – vor jedem Release laufen lassen:
#
#   bash tests.sh            (alle Tests, ca. 1–2 Minuten)
#   bash tests.sh bild       (nur Tests, deren Name „bild“ enthält)
#
# Erzeugt alle Testdateien selbst (Video, HDR-Video, GIF, Ton, iPhone-artiges
# HEIC mit Drehung + GPS …), ruft payload/konvertieren.sh über den Test-Schalter
# KONVERTIEREN_AUSWAHL auf und prüft die Ergebnisse. Schreibt in ein eigenes
# Protokoll, zeigt keine Fenster. Braucht bin/arm64/ffmpeg oder ein installiertes Tool.

cd "$(dirname "$0")"
FILTER="${1:-}"
FF=""
for c in bin/arm64/ffmpeg bin/ffmpeg "$HOME/Library/Application Support/Konvertieren/ffmpeg"; do
  [ -x "$c" ] && { FF="$(cd "$(dirname "$c")" && pwd)/$(basename "$c")"; break; }
done
[ -n "$FF" ] || { echo "ffmpeg nicht gefunden (bin/arm64/ffmpeg)"; exit 1; }

W="$(mktemp -d "${TMPDIR:-/tmp}/konvertieren-tests.XXXXXX")"
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/app" "$W/src"
cp payload/konvertieren.sh "$W/app/"; ln -s "$FF" "$W/app/ffmpeg"
export KONVERTIEREN_LOG="$W/test.log"
PASS=0; FAIL=0; FAILED=""

now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
info() { "$FF" -hide_banner -nostdin -i "$1" 2>&1; }
# Bildgröße so, wie sie angezeigt wird (mit EXIF-Drehung) – über ImageIO
shown() {
  osascript -l JavaScript - "$1" 2>/dev/null <<'EOF'
ObjC.import('ImageIO'); ObjC.import('Foundation');
function run(a) {
  var s = $.CGImageSourceCreateWithURL($.NSURL.fileURLWithPath(a[0]), null);
  var p = ObjC.castRefToObject($.CGImageSourceCopyPropertiesAtIndex(s, 0, null));
  function n(k) { var v = p.objectForKey(k); return (v && !v.isNil()) ? v.intValue : 0; }
  var w = n('PixelWidth'), h = n('PixelHeight'), o = n('Orientation') || 1;
  var gps = p.objectForKey('{GPS}'); gps = gps && !gps.isNil();
  return (o >= 5 && o <= 8 ? h + 'x' + w : w + 'x' + h) + (gps ? ' GPS' : '');
}
EOF
}
vdims()  { info "$1" | grep -m1 'Video:' | grep -o ' [0-9]\{2,5\}x[0-9]\{2,5\}' | head -1 | tr -d ' '; }
vcodec() { info "$1" | grep -m1 'Video:' | sed 's/.*Video: \([a-z0-9]*\).*/\1/'; }
dur()    { info "$1" | awk -F'[:, ]+' '/Duration:/ { printf "%.1f", $3*3600 + $4*60 + $5; exit }'; }
has_audio() { info "$1" | grep -q 'Audio:'; }
x264()   { LC_ALL=C grep -a -q 'x264 - core' "$1"; }   # x264 schreibt sich in die Datei, der Mac-Encoder nicht
size()   { stat -f %z "$1"; }
psnr()   { "$FF" -hide_banner -nostdin -i "$1" -i "$2" -lavfi "[0:v]format=yuv444p,setsar=1[a];[1:v]format=yuv444p,setsar=1[b];[a][b]psnr" -f null - 2>&1 | grep -o 'average:[0-9.inf]*' | cut -d: -f2 | cut -d. -f1; }
near()   { awk -v a="$1" -v b="$2" -v t="${3:-0.3}" 'BEGIN { d = a - b; if (d < 0) d = -d; exit !(d <= t) }'; }

ok()   { PASS=$((PASS + 1)); printf '  \033[32m✓\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); FAILED="$FAILED
  ✗ $1"; printf '  \033[31m✗ %s\033[0m\n' "$1"; }
check() { local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }

# konv <test-name> <auswahl> <dateien …>  → Ergebnisse in $W/case/, OUT = erste neue Datei
konv() {
  local name="$1" sel="$2"; shift 2
  CASE="$W/case"; rm -rf "$CASE"; mkdir -p "$CASE"
  local f args=()
  for f in "$@"; do cp "$W/src/$f" "$CASE/"; args+=("$CASE/$f"); done
  : >"$KONVERTIEREN_LOG"
  local t0; t0=$(now)
  KONVERTIEREN_AUSWAHL="$sel" bash "$W/app/konvertieren.sh" "${args[@]}" >/dev/null 2>&1
  T=$(awk -v a="$t0" -v b="$(now)" 'BEGIN { printf "%.1f", b - a }')
  OUT=""; for f in "$CASE"/*; do
    case " $* " in *" $(basename "$f") "*) ;; *) [ -z "$OUT" ] && OUT="$f" ;; esac
  done
  NEW=$(( $(ls "$CASE" | wc -l) - $# ))
}
want() { [ -n "$FILTER" ] && case "$1" in *"$FILTER"*) ;; *) return 1 ;; esac; echo "▸ $1"; }
logged() { grep -q "$1" "$KONVERTIEREN_LOG"; }

# ---------------------------------------------------------------------------
echo "Erzeuge Testdateien …"
S="$W/src"
"$FF" -v error -f lavfi -i testsrc2=d=3:s=1920x1080:r=25 -f lavfi -i sine=d=3 -c:v libx264 -crf 15 -pix_fmt yuv420p \
  -color_primaries bt709 -color_trc bt709 -colorspace bt709 -c:a aac -shortest "$S/sdr.mov"
"$FF" -v error -f lavfi -i testsrc2=d=2:s=1280x720:r=25 -f lavfi -i sine=d=2 -c:v libx264 -crf 15 -pix_fmt yuv420p -c:a aac -shortest "$S/ohne_farbangabe.mov"
"$FF" -v error -f lavfi -i testsrc2=d=2:s=1080x1920:r=30 -f lavfi -i sine=d=2 \
  -vf "zscale=tin=bt709:min=bt709:pin=bt709:t=arib-std-b67:m=bt2020nc:p=bt2020,format=yuv420p10le" \
  -c:v libx265 -x265-params log-level=error -crf 20 -tag:v hvc1 -color_primaries bt2020 -color_trc arib-std-b67 -colorspace bt2020nc \
  -c:a aac -shortest "$S/hdr.mov"
"$FF" -v error -f lavfi -i testsrc=d=1:s=640x360:r=25 -c:v libx264 -pix_fmt yuv420p "$S/stumm.mov"
"$FF" -v error -f lavfi -i testsrc=d=2:s=320x240:r=10 "$S/anim.gif"
"$FF" -v error -f lavfi -i sine=d=3:f=440 -c:a pcm_s16le "$S/ton.wav"
"$FF" -v error -f lavfi -i testsrc2=s=1200x800 -frames:v 1 "$S/bild.png"
"$FF" -v error -f lavfi -i testsrc2=s=600x400 -frames:v 1 -c:v libaom-av1 -still-picture 1 "$S/foto.avif" 2>/dev/null
# iPhone-artiges HEIC: 4032×3024 gespeichert, Drehung 6 (= hochkant angezeigt), mit GPS + Kamera
"$FF" -v error -f lavfi -i testsrc2=s=4032x3024 -frames:v 1 "$W/roh.png"
osascript -l JavaScript - "$W/roh.png" "$S/foto.heic" >/dev/null <<'EOF'
ObjC.import('ImageIO'); ObjC.import('Foundation');
function run(a) {
  var src = $.CGImageSourceCreateWithURL($.NSURL.fileURLWithPath(a[0]), null);
  var img = $.CGImageSourceCreateImageAtIndex(src, 0, null);
  var dest = $.CGImageDestinationCreateWithURL($.NSURL.fileURLWithPath(a[1]), $('public.heic'), 1, null);
  var p = $.NSMutableDictionary.dictionary, gps = $.NSMutableDictionary.dictionary, tiff = $.NSMutableDictionary.dictionary;
  p.setObjectForKey($.NSNumber.numberWithInt(6), 'Orientation');
  gps.setObjectForKey($.NSNumber.numberWithDouble(48.137), 'Latitude'); gps.setObjectForKey('N', 'LatitudeRef');
  gps.setObjectForKey($.NSNumber.numberWithDouble(11.575), 'Longitude'); gps.setObjectForKey('E', 'LongitudeRef');
  tiff.setObjectForKey('Apple', 'Make');
  p.setObjectForKey(gps, '{GPS}'); p.setObjectForKey(tiff, '{TIFF}');
  $.CGImageDestinationAddImage(dest, img, p);
  return $.CGImageDestinationFinalize(dest);
}
EOF
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do cp "$S/foto.heic" "$S/serie$i.heic"; done
# großes JPG (24 MP, wie aus Kamera/Lightroom) und ein Bild im P3-Farbraum (wie vom iPhone)
"$FF" -v error -f lavfi -i "testsrc2=s=6000x4000,noise=alls=6:allf=t" -frames:v 1 -q:v 2 "$S/kamera.jpg"
sips -m "/System/Library/ColorSync/Profiles/Display P3.icc" "$S/bild.png" --out "$S/p3.png" >/dev/null 2>&1
"$FF" -v error -f lavfi -i sine=d=3:f=440 -c:a libmp3lame -b:a 320k "$S/ton.mp3"
for f in sdr.mov ohne_farbangabe.mov hdr.mov stumm.mov anim.gif ton.wav ton.mp3 bild.png p3.png kamera.jpg foto.avif foto.heic; do
  [ -s "$S/$f" ] || { echo "Testdatei $f konnte nicht erzeugt werden"; exit 1; }
done
[ "$(shown "$S/foto.heic")" = "3024x4032 GPS" ] || { echo "Test-HEIC falsch: $(shown "$S/foto.heic")"; exit 1; }
echo

# ---------------------------------------------------------------------------
if want "video-mp4"; then
  konv a "MP4|Originalgröße|||" sdr.mov
  check "MP4 Originalgröße: 1920x1080, H.264, mit Ton"  [ "$(vdims "$OUT")" = 1920x1080 -a "$(vcodec "$OUT")" = h264 ]
  check "… über den Mac-Encoder (Farbangabe vorhanden)" eval '! x264 "$OUT"'
  check "… Ton vorhanden" has_audio "$OUT"
  konv a "MP4|Originalgröße|||" ohne_farbangabe.mov
  check "MP4 ohne Farbangabe → x264" x264 "$OUT"
  konv a "MP4|720p|||" sdr.mov
  check "MP4 720p: 1280x720, x264, Name _720p" [ "$(vdims "$OUT")" = 1280x720 -a "$(basename "$OUT")" = sdr_720p.mp4 ]
  KONVERTIEREN_OHNE_HW=1 konv a "MP4|Originalgröße|||" sdr.mov
  check "MP4 Originalgröße ohne Hardware → x264" x264 "$OUT"
  konv a "MP4|Originalgröße|||307200" sdr.mov
  check "MP4 max. 300 KB: ≤ 300 KB oder Hinweis" eval '[ "$(size "$OUT")" -le 307200 ] || logged "so klein wie gewünscht"'
  check "… über x264" x264 "$OUT"
fi

if want "video-hdr"; then
  konv a "MP4|Originalgröße|||" hdr.mov
  check "HDR → MP4: 1080x1920, BT.709 (Tonemapping)" [ "$(vdims "$OUT")" = 1080x1920 ]
  check "… Farbangabe bt709" eval 'info "$OUT" | grep -m1 "Video:" | grep -q bt709'
  check "… Log: HDR→SDR" logged "HDR→SDR"
  konv a "MP4|360p|||" hdr.mov
  check "HDR → MP4 360p: 360x640" [ "$(vdims "$OUT")" = 360x640 ]
  konv a "MOV|ProRes 422 HQ|||" hdr.mov
  check "HDR → ProRes HQ: HDR bleibt (arib-std-b67)" eval 'info "$OUT" | grep -q "arib-std-b67" && info "$OUT" | grep -q "prores (HQ)"'
  konv a "GIF|480 px|||" hdr.mov
  check "HDR → GIF 480: 270x480" [ "$(vdims "$OUT")" = 270x480 ]
fi

if want "video-prores"; then
  konv a "MOV|ProRes 422|||" sdr.mov
  check "ProRes 422: richtiges Profil, Name _prores" eval 'info "$OUT" | grep -q "prores (Standard)" && [ "$(basename "$OUT")" = sdr_prores.mov ]'
  check "… Farben stimmen (PSNR ≥ 35 dB)" [ "$(psnr "$OUT" "$S/sdr.mov")" -ge 35 ]
  konv a "MOV|ProRes 422 LT|||" ohne_farbangabe.mov
  check "ProRes ohne Farbangabe: Farben stimmen (PSNR ≥ 35 dB)" [ "$(psnr "$OUT" "$S/ohne_farbangabe.mov")" -ge 35 ]
  KONVERTIEREN_OHNE_HW=1 konv a "MOV|ProRes 422|||" sdr.mov
  check "ProRes ohne Hardware (Software-Weg) klappt" eval 'info "$OUT" | grep -q "prores (Standard)"'
fi

if want "video-andere"; then
  konv a "GIF|320 px|||" sdr.mov
  check "GIF 320: lange Seite 320 (320x180)" [ "$(vdims "$OUT")" = 320x180 ]
  konv a "MP3|192 kbit/s|||" sdr.mov
  check "Video → MP3: Dauer 3 s" near "$(dur "$OUT")" 3
  konv a "MP3|192 kbit/s|||" stumm.mov
  check "Video ohne Ton → MP3: Fehler + Ton-Tipp" eval '[ "$NEW" -eq 0 ] && logged "keinen Ton"'
  konv a "MP4|Originalgröße||||0.5|2|1|" sdr.mov
  check "Kürzen 0,5–2 s + ohne Ton: 1,5 s, kein Ton" eval 'near "$(dur "$OUT")" 1.5 && ! has_audio "$OUT"'
  check "… Name _gekürzt_ohne_ton" [ "$(basename "$OUT")" = sdr_gekürzt_ohne_ton.mp4 ]
  konv a "MP4|Originalgröße|||||2||" sdr.mov
  check "Kürzen nur Ende (bis 2 s)" near "$(dur "$OUT")" 2
  konv a "JPG|Mitte|||" sdr.mov
  check "Standbild Mitte: 1920x1080, Name _bild_0-02" [ "$(shown "$OUT")" = 1920x1080 -a "$(basename "$OUT")" = sdr_bild_0-02.jpg ]
  konv a "PNG|Ende|||" hdr.mov
  check "Standbild Ende aus HDR: 1080x1920 PNG" [ "$(shown "$OUT")" = 1080x1920 -a "$(basename "$OUT")" = hdr_bild_ende.png ]
  konv a "JPG|Mitte||||99|||" sdr.mov
  check "Zeitpunkt hinter dem Ende → Fehler mit Grund" eval '[ "$NEW" -eq 0 ] && logged "liegt hinter dem Ende"'
  konv a "JPG|Mitte|||102400|1|||" sdr.mov
  check "Standbild bei 1 s, max. 100 KB" eval '[ "$(size "$OUT")" -le 102400 ] && [ "$(basename "$OUT")" = sdr_bild_0-01.jpg ]'
fi

if want "gif"; then
  konv a "MP4|Originalgröße|||" anim.gif
  check "Animiertes GIF → MP4" eval '[ "$(vcodec "$OUT")" = h264 ] && near "$(dur "$OUT")" 2 0.5'
  konv a "GIF|320 px|||" anim.gif
  check "Animiertes GIF → GIF 320: Name _320px" [ "$(basename "$OUT")" = anim_320px.gif ]
  konv a "PNG|Anfang|||" anim.gif
  check "Animiertes GIF → Standbild" [ "$(shown "$OUT")" = 320x240 ]
fi

if want "audio"; then
  konv a "MP3|128 kbit/s|||" ton.wav
  check "WAV → MP3 128: 3 s" near "$(dur "$OUT")" 3
  konv a "M4A|256 kbit/s|||" ton.wav
  check "WAV → M4A" eval 'info "$OUT" | grep -q "Audio: aac"'
  konv a "AAC|128 kbit/s||||1|2||" ton.wav
  check "WAV → AAC gekürzt 1–2 s" near "$(dur "$OUT")" 1
  konv a "MP3|128 kbit/s|||" ton.mp3
  check "MP3 → MP3 128 (zum Verkleinern)" eval '[ -s "$OUT" ] && [ "$(size "$OUT")" -lt "$(size "$S/ton.mp3")" ]'
  konv a "MP3|320 kbit/s|||30720" ton.wav
  check "MP3 max. 30 KB" eval '[ "$(size "$OUT")" -le 30720 ] || logged "so klein wie gewünscht"'
fi

if want "bild"; then
  konv a "JPG|Originalgröße|||" foto.heic
  check "HEIC → JPG: hochkant 3024x4032, GPS bleibt" [ "$(shown "$OUT")" = "3024x4032 GPS" ]
  konv a "JPG|Originalgröße|600|400|" foto.heic
  check "HEIC → JPG max. 600×400: 300x400, Name _300x400" [ "$(shown "$OUT" | cut -d' ' -f1)" = 300x400 -a "$(basename "$OUT")" = foto_300x400.jpg ]
  konv a "JPG|Originalgröße|||||||1" foto.heic
  check "Metadaten entfernen: kein GPS, bleibt hochkant" [ "$(shown "$OUT")" = 3024x4032 ]
  konv a "WebP|Klein (1080 px)|||" foto.heic
  check "HEIC → WebP Klein: 810x1080" [ "$(shown "$OUT" | cut -d' ' -f1)" = 810x1080 ]
  konv a "JPG|Originalgröße|||51200" bild.png
  check "PNG → JPG max. 50 KB" [ "$(size "$OUT")" -le 51200 ]
  konv a "PNG|Mittel (1920 px)|||" foto.avif
  check "AVIF → PNG (nicht vergrößert): 600x400" [ "$(shown "$OUT")" = 600x400 ]
  konv a "JPG|Originalgröße|||" kamera.jpg
  check "JPG → JPG wird angeboten" eval 'grep -q "^MENÜ: .* JPG|Originalgröße|" "$KONVERTIEREN_LOG"'
  konv a "JPG|Originalgröße|||307200" kamera.jpg
  check "JPG → JPG max. 300 KB: ≤ 300 KB, mind. 150 KB genutzt (${T} s)" [ "$(size "$OUT")" -le 307200 -a "$(size "$OUT")" -ge 153600 ]
  check "… Original unverändert, neue Datei daneben" eval '[ "$(ls "$CASE" | wc -l)" -eq 2 ] && cmp -s "$CASE/kamera.jpg" "$S/kamera.jpg"'
  konv a "WebP|Originalgröße|||307200" kamera.jpg
  check "24-MP-Foto → WebP max. 300 KB in unter 12 s (${T} s)" eval '[ "$(size "$OUT")" -le 307200 ] && awk -v t="$T" "BEGIN { exit !(t < 12) }"'
  konv a "WebP|Originalgröße|||" p3.png
  check "P3-Bild → WebP: Farben wie sRGB-Original (PSNR ≥ 32 dB, ohne Umwandlung ~19)" [ "$(psnr "$OUT" "$S/bild.png")" -ge 32 ]
fi

if want "serie"; then
  konv a "JPG|Klein (1080 px)|||" serie1.heic serie2.heic serie3.heic serie4.heic serie5.heic serie6.heic \
                                   serie7.heic serie8.heic serie9.heic serie10.heic serie11.heic serie12.heic
  check "12 Fotos auf einmal: 12 Ergebnisse (${T} s)" [ "$NEW" -eq 12 ]
  check "… alle richtig benannt und hochkant" eval '(
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do [ "$(shown "$CASE/serie${i}_810x1080.jpg" | cut -d" " -f1)" = 810x1080 ] || exit 1; done )'
  check "… keine Fehler im Protokoll" eval '! logged FEHLER'
  cp "$S/bild.png" "$S/serie1.png"; printf 'kaputt' >"$S/kaputt.jpg"
  konv a "WebP|Originalgröße|||||||1" serie1.heic serie2.heic serie3.heic serie1.png kaputt.jpg
  check "Serie WebP + Metadaten: 4 Ergebnisse, kaputte Datei als Fehler" eval '[ "$NEW" -eq 4 ] && logged "FEHLER"'
  check "… gleicher Name (serie1.heic + serie1.png) → „serie1 2.webp“" eval '[ -s "$CASE/serie1.webp" ] && [ -s "$CASE/serie1 2.webp" ]'
  check "… kein GPS, hochkant" [ "$(shown "$CASE/serie2.webp")" = 3024x4032 ]
  # Abbrechen mitten in einer Serie: fertige Bilder bleiben, keine halben Dateien, keine Prozesse übrig
  rm -rf "$W/case"; mkdir -p "$W/case"; : >"$KONVERTIEREN_LOG"; args=()
  for i in $(seq 1 60); do cp "$S/foto.heic" "$W/case/b$i.heic"; args+=("$W/case/b$i.heic"); done
  KONVERTIEREN_AUSWAHL="PNG|Originalgröße|||" bash "$W/app/konvertieren.sh" "${args[@]}" >/dev/null 2>&1 & P=$!
  sleep 1.5; T2=$(ls -td "${TMPDIR:-/tmp}"/konvertieren.* 2>/dev/null | head -1); touch "$T2/abbruch"; wait $P 2>/dev/null
  n=$(ls "$W/case"/*.png 2>/dev/null | wc -l | tr -d ' ')
  check "Serie abbrechen: $n von 60 fertig, Rest übersprungen" [ "$n" -gt 0 -a "$n" -lt 60 ]
  check "… alle gespeicherten Bilder vollständig und hochkant" eval '( for f in "$W/case"/*.png; do [ "$(shown "$f" | cut -d" " -f1)" = 3024x4032 ] || exit 1; done )'
  check "… keine Prozesse übrig" eval '! pgrep -P $P >/dev/null && logged ABGEBROCHEN'
fi

if want "sonstiges"; then
  konv a "JPG|Originalgröße|||" foto.heic ton.wav
  check "Mischauswahl (Bild + Ton) → Hinweis, nichts konvertiert" eval '[ "$NEW" -eq 0 ] && logged "nur eine Art"'
  rm -f "$W/app"/letzte_auswahl_*
  konv a "WebP|Klein (1080 px)|||" bild.png; konv a "MP4|720p|||" sdr.mov; konv a "JPG|Originalgröße|||" foto.heic
  check "Letzte Auswahl je Dateiart gemerkt (Bild: JPG, Video: MP4 720p)" \
    [ "$(cat "$W/app/letzte_auswahl_image")" = "JPG|Originalgröße" -a "$(cat "$W/app/letzte_auswahl_video")" = "MP4|720p" ]
  check "… und beim nächsten Bild als Vorauswahl übergeben (WebP Klein)" eval 'grep -q "^MENÜ: .* image [A-Za-z0-9,]* WebP|Klein (1080 px) JPG|" "$KONVERTIEREN_LOG"'
  konv a "JPG|Originalgröße|||" foto.heic
  cp "$CASE/foto.jpg" "$CASE/foto.jpg.bak"; KONVERTIEREN_AUSWAHL="JPG|Originalgröße|||" bash "$W/app/konvertieren.sh" "$CASE/foto.heic" >/dev/null 2>&1
  check "Name schon vergeben → „foto 2.jpg“, Original bleibt" eval '[ -s "$CASE/foto 2.jpg" ] && cmp -s "$CASE/foto.jpg" "$CASE/foto.jpg.bak"'
  # Abbrechen: wie der Knopf im Fortschrittsfenster (abbruch-Datei + ffmpeg beenden)
  rm -rf "$W/case"; mkdir -p "$W/case"; : >"$KONVERTIEREN_LOG"
  "$FF" -v error -f lavfi -i testsrc2=d=30:s=1920x1080:r=25 -c:v libx264 -preset ultrafast -pix_fmt yuv420p "$W/case/lang.mov"
  KONVERTIEREN_AUSWAHL="MOV|ProRes 422 HQ|||" KONVERTIEREN_OHNE_HW=1 bash "$W/app/konvertieren.sh" "$W/case/lang.mov" >/dev/null 2>&1 & P=$!
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    sleep 0.1; T2=$(ls -td "${TMPDIR:-/tmp}"/konvertieren.* 2>/dev/null | head -1); pgrep -P $P -x ffmpeg >/dev/null && break
  done
  touch "$T2/abbruch"; pkill -KILL -P $P -x ffmpeg; wait $P 2>/dev/null
  check "Abbrechen: keine halbe Datei, Log ABGEBROCHEN" eval '[ "$(ls "$W/case" | wc -l)" -eq 1 ] && logged ABGEBROCHEN'
fi

# ---------------------------------------------------------------------------
echo
if [ $FAIL -eq 0 ]; then printf '\033[32mAlle %d Tests bestanden.\033[0m\n' $PASS
else printf '\033[31m%d von %d Tests fehlgeschlagen:\033[0m%s\n\nProtokoll des letzten Tests:\n' $FAIL $((PASS + FAIL)) "$FAILED"; tail -20 "$KONVERTIEREN_LOG"; exit 1; fi
