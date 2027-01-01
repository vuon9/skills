// Package film films the window of the app it is in, and presses its keys. Only
// that window is in the film, over a color, a photo, or nothing. shoot.sh puts a
// take into an app, and says where the film goes and what is behind the window.
package film

/*
#cgo CFLAGS: -fobjc-arc -Wno-deprecated-declarations
#cgo LDFLAGS: -framework AppKit -framework QuartzCore
#include <stdlib.h>
#include "film.h"
*/
import "C"

import (
	"fmt"
	"io"
	"log"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
	"unsafe"
)

// Take is how to film.
type Take struct {
	Title string // of the window, or "" for the only one, or the one that has the keys
	Pad   int    // the room around the window in points, or 0 for 60
	FPS   int    // or 0 for 30
}

// Hand does what a person does in the window.
type Hand struct{}

// Wait lets the film run on for ms milliseconds.
func (Hand) Wait(ms int) { time.Sleep(time.Duration(ms) * time.Millisecond) }

// Type types s, as fast as a person who types well.
func (h Hand) Type(s string) {
	for _, r := range s {
		C.filmKey(C.uint(r), 0, 0)
		h.Wait(110)
	}
}

var names = map[string]struct{ char, code int }{
	"Enter": {'\r', 36}, "Esc": {0x1b, 53}, "Tab": {'\t', 48}, "Space": {' ', 49}, "Backspace": {0x7f, 51},
	"Up": {0xf700, 126}, "Down": {0xf701, 125}, "Left": {0xf702, 123}, "Right": {0xf703, 124},
	"PageUp": {0xf72c, 116}, "PageDown": {0xf72d, 121}, "Home": {0xf729, 115}, "End": {0xf72b, 119},
}

// Key presses a key so many times, such as "Down" or "Cmd-K".
func (h Hand) Key(name string, times int) {
	mods := 0
	for i, m := range []string{"Shift-", "Ctrl-", "Alt-", "Cmd-"} { // in the order of NSEventModifierFlags
		if strings.Contains(name, m) {
			name, mods = strings.Replace(name, m, "", 1), mods|1<<(17+i)
		}
	}
	k, ok := names[name]
	if !ok {
		if len([]rune(name)) != 1 {
			fail("there is no key %q", name)
		}
		k.char = int([]rune(strings.ToLower(name))[0])
	}
	for range times {
		C.filmKey(C.uint(k.char), C.int(k.code), C.ulong(mods))
		h.Wait(220)
	}
}

// Move puts the pointer at a place in the window, in points from its upper left
// corner. The film does not show the pointer, only what the app does under it.
func (Hand) Move(x, y int) { C.filmMouse(C.int(x), C.int(y), 0) }

// Click clicks there.
func (h Hand) Click(x, y int) {
	h.Move(x, y)
	h.Wait(120)
	C.filmMouse(C.int(x), C.int(y), 1)
}

// Shoot films while act runs, and then quits the app. Start it with go, from init.
func (t Take) Shoot(act func(h Hand)) {
	out, back := os.Getenv("FILM_OUT"), os.Getenv("FILM_BACK")
	clear := back == "none"
	if clear && os.Getenv("FILM_STAGE") != "" {
		fail("a film with nothing behind the window is not made in a VM")
	}
	if clear != strings.HasSuffix(out, ".mov") {
		fail("a film with nothing behind the window is a .mov, and every other one is an .mp4: %s is not", out)
	}
	if _, err := os.Stat(out); err == nil {
		fail("%s is there already, and a film is never written over another", out)
	}
	if t.Pad == 0 {
		t.Pad = 60
	}
	if t.FPS == 0 {
		t.FPS = 30
	}
	title := C.CString(t.Title)
	defer C.free(unsafe.Pointer(title))
	// An app can put its view in another window as it starts, so the window has to be
	// the same one for a while. By then it has its fonts, and it has glided open.
	for start, since := time.Now(), time.Now(); time.Since(since) < 1500*time.Millisecond; time.Sleep(50 * time.Millisecond) {
		if C.filmFind(title) == 0 {
			since = time.Now()
		}
		if time.Since(start) > 30*time.Second {
			fail("no window came in 30 seconds")
		}
	}
	b := C.CString(back)
	defer C.free(unsafe.Pointer(b))
	if why := C.filmSet(b, C.int(t.Pad)); why != nil {
		fail("%s", C.GoString(why))
	}
	time.Sleep(300 * time.Millisecond)

	if os.Getenv("FILM_STAGE") != "" {
		t.stage(act)
	}
	var wide, high C.int
	if C.filmFrame(nil, &wide, &high) == 0 {
		fail("macOS gives no picture of the window")
	}
	begun = out
	pipe, done := encode(out, clear, int(wide), int(high), t.FPS)
	over := make(chan bool)
	go func() {
		act(Hand{})
		close(over)
	}()
	// A picture that comes late is there for the frames it missed too, so the film
	// is as long as what happened.
	frame, same := make([]byte, int(wide)*int(high)*4), 0
	n, start := 0, time.Now()
	for run := true; run; {
		select {
		case <-over:
			run = false
		default:
		}
		if C.filmFrame((*C.uchar)(unsafe.Pointer(&frame[0])), &wide, &high) == 0 {
			fail("the window is gone. Let the take end before the app closes it")
		}
		to := int(time.Since(start).Seconds()*float64(t.FPS)) + 1
		same += max(to-n-1, 0)
		for ; n < to; n++ {
			if _, err := pipe.Write(frame); err != nil {
				fail("ffmpeg stopped: %v", err)
			}
		}
		time.Sleep(time.Until(start.Add(time.Duration(n) * time.Second / time.Duration(t.FPS))))
	}
	pipe.Close()
	if err := done(); err != nil {
		fail("ffmpeg: %v", err)
	}
	C.filmEnd()
	sheet := strings.TrimSuffix(out, out[len(out)-4:]) + "-sheet.png"
	pick := fmt.Sprintf("select='not(mod(n\\,%d))',scale=480:-2,tile=4x3", max(n/12, 1))
	if said, err := exec.Command("ffmpeg", "-v", "error", "-y", "-i", out, "-vf", pick, "-frames:v", "1", "-fps_mode", "passthrough", sheet).CombinedOutput(); err != nil {
		fail("no sheet: %s", said)
	}
	fmt.Printf("%s: %.1f seconds, %d x %d, %d of %d frames are the one before\n%s: look at it\n", out, float64(n)/float64(t.FPS), wide, high, same, n, sheet)
	os.Exit(0)
}

// stage does the take while something else records the screen. It prints where on
// the screen the film is, in pixels, and where a mark is, which is magenta while
// act runs and black before and after.
func (t Take) stage(act func(h Hand)) {
	var at [6]C.int
	C.filmArea(&at[0])
	fmt.Println("stage", at[0], at[1], at[2], at[3], at[4], at[5], t.FPS)
	C.filmMark(0)
	time.Sleep(700 * time.Millisecond)
	C.filmMark(1)
	act(Hand{})
	C.filmMark(0)
	time.Sleep(700 * time.Millisecond)
	C.filmEnd()
	os.Exit(0)
}

// encode starts ffmpeg, which takes the frames.
func encode(out string, clear bool, wide, high, fps int) (io.WriteCloser, func() error) {
	args := []string{"-v", "error", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", fmt.Sprintf("%dx%d", wide, high), "-r", strconv.Itoa(fps), "-i", "-"}
	if clear {
		args = append(args, "-vf", "unpremultiply=inplace=1", "-c:v", "prores_ks", "-profile:v", "4444", "-pix_fmt", "yuva444p10le", "-alpha_bits", "16")
	} else {
		args = append(args, "-vf", "format=rgb0,crop=trunc(iw/2)*2:trunc(ih/2)*2,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
			"-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-c:v", "libx264", "-crf", "15", "-preset", "veryfast", "-movflags", "+faststart")
	}
	cmd := exec.Command("ffmpeg", append(args, out)...)
	cmd.Stderr = os.Stderr
	pipe, err := cmd.StdinPipe()
	if err == nil {
		err = cmd.Start()
	}
	if err != nil {
		fail("ffmpeg does not start (brew install ffmpeg): %v", err)
	}
	return pipe, cmd.Wait
}

var begun string // the film that is not whole yet

func fail(why string, args ...any) {
	if C.filmTouched() != 0 {
		why += ". Somebody clicked or typed meanwhile, which can close a window. Film it again"
	}
	C.filmEnd()
	os.Remove(begun)
	log.Fatalf("film: "+why, args...)
}
