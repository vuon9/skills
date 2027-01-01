#!/bin/sh
# shoot.sh films an app with a take, without a change to the app's folder:
#   shoot.sh <folder of the app> <take.go> <film> [background] [flags of the app]
# The background is none, a color, colors with commas between them, or a photo.
# With FILM_VM it films in that macOS VM of VMPal, and nobody has to leave the mouse.
set -e
[ $# -ge 3 ] || { sed -n '2,5p' "$0"; exit 1; }
full() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
skill=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$1" && pwd) take=$(full "$2") FILM_OUT=$(full "$3") FILM_BACK=${4:-#2a4dc7,#9e4dcc,#fa8c73}
case $FILM_BACK in none | \#*) ;; *) FILM_BACK=$(full "$FILM_BACK") ;; esac
export FILM_OUT FILM_BACK
shift 3
[ $# -eq 0 ] || shift

tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
mod=$(cd "$app" && go env GOMOD)
cp "$mod" "$tmp/go.mod"
cp "$(dirname "$mod")/go.sum" "$tmp/go.sum"
go mod edit -require=app-demo.local/film@v0.0.0 -replace="app-demo.local/film=$skill/film" "$tmp/go.mod"
printf '{"Replace": {"%s/zz_take.go": "%s"}}' "$app" "$take" >"$tmp/overlay.json"
(cd "$app" && go build -modfile="$tmp/go.mod" -overlay="$tmp/overlay.json" -o "$tmp/app" .)
if [ -z "$FILM_VM" ]; then
	"$tmp/app" "$@"
	exit
fi

# The app does the take in the VM, and the recorder of macOS there records the whole
# screen. ffmpeg cuts the film out of that here.
[ ! -e "$FILM_OUT" ] || { echo "$FILM_OUT is there already"; exit 1; }
vm() { vmpal exec "$FILM_VM" -- "$@"; }
press() { vmpal ui "$FILM_VM" "$@" --no-settle --observe none >/dev/null; }
vm /bin/launchctl submit -l film.awake -- /usr/bin/caffeinate -d -i -u -t 300 # its screen stays on
sleep 1
vmpal sign-in "$FILM_VM" >/dev/null
to=$(vm /usr/bin/defaults read com.apple.screencapture location-screenrecording) ||
	{ echo "choose a folder for recordings in the VM: Cmd-Shift-5, Options, Other Location. VMPal may not read its Desktop"; exit 1; }
there=/tmp/film-$$ back=$FILM_BACK failed=
mkdir "$tmp/in"
mv "$tmp/app" "$tmp/in/app"
cp "$skill/record.js" "$tmp/in"
case $back in \#*) ;; none) ;; *) cp "$back" "$tmp/in/photo" && back=$there/photo ;; esac
vmpal cp "$tmp/in" "$FILM_VM:$there"
trap 'vm /bin/launchctl remove film.awake; vm /bin/rm -r "$there"; rm -r "$tmp"' EXIT
press key super+shift+5
for try in 1 2 3 4 5 6 7 8; do
	sleep 1
	button=$(vm /usr/bin/osascript -l JavaScript "$there/record.js" 2>/dev/null) && break
done
sleep 1
press click $button
press move 1279 600 # the pointer goes out of the film
sleep 3
vm /usr/bin/env FILM_STAGE=1 FILM_OUT="$there/film.mp4" FILM_BACK="$back" "$there/app" "$@" >"$tmp/said" || failed=yes
press key super+ctrl+Escape
sleep 4
last=$(vm /usr/bin/find "$to" -name "*.mov" -newer "$there/record.js") # never an older one, which is somebody's
[ -n "$last" ] || { echo "the recorder of macOS did not start in the VM"; cat "$tmp/said"; exit 1; }
[ -n "$failed" ] || vmpal cp "$FILM_VM:$last" "$tmp/all.mov"
vm /bin/rm "$last"
[ -z "$failed" ] || { cat "$tmp/said"; exit 1; }
set -- $(grep '^stage ' "$tmp/said")
x=$2 y=$3 wide=$4 high=$5 markx=$6 marky=$7 fps=$8
# Only magenta is bright after this, and nothing else on a desktop is that.
magenta=colorchannelmixer=rr=.5:rg=-1:rb=.5:gr=.5:gg=-1:gb=.5:br=.5:bg=-1:bb=.5
times=$(ffmpeg -hide_banner -i "$tmp/all.mov" -vf "crop=20:20:$markx+10:$marky+10,format=gbrp,$magenta,blackdetect=d=0.1:pix_th=0.3" -an -f null - 2>&1 | grep -o 'black_[se][a-z]*:[0-9.]*')
start=$(echo "$times" | sed -n 's/black_end://p' | head -1)
end=$(echo "$times" | sed -n 's/black_start://p' | sed -n 2p)
ffmpeg -v error -i "$tmp/all.mov" -an -vf "crop=$wide/2*2:$high/2*2:$x:$y,trim=$start:$end,setpts=PTS-STARTPTS,fps=$fps,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p" \
	-color_primaries bt709 -color_trc bt709 -colorspace bt709 -c:v libx264 -crf 15 -preset veryfast -movflags +faststart "$FILM_OUT"
n=$(ffprobe -v error -select_streams v -show_entries stream=nb_frames -of csv=p=0 "$FILM_OUT")
ffmpeg -v error -y -i "$FILM_OUT" -vf "select='not(mod(n\,$((n / 12 + 1))))',scale=480:-2,tile=4x3" -frames:v 1 -fps_mode passthrough "${FILM_OUT%.*}-sheet.png"
echo "$FILM_OUT: $n frames, $fps a second, $wide x $high. Look at ${FILM_OUT%.*}-sheet.png"
