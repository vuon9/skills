---
name: app-demo
description: "Use when making a short demo video of a macOS app written in Go with Gio, such as one built with rime, for a post, a pull request or a README. Films only the app's window, with no background, over a color or colors, or over a photo, while a script types and clicks in it. It can film in a VMPal VM, so that nobody has to leave the mouse alone."
---

# App demo

A short film of one window. A script does what a person would do, so every film of it is the same. What is on the desktop is never in it.

## Rules

- **The real app.** `scripts/shoot.sh` adds the script to the build and changes no file of the app. Do not add a demo mode to an app.
- **Made-up data only.** Nothing of a real person, account or company is on the screen. An app that opens real data needs its own home folder for the film: put `HOME=<an empty folder>` before the command.
- **Short.** 5 to 15 seconds, and one thing to show.
- **The first frame is the cover.** X shows it before the film plays, and nobody can pick another one. Start with a window that looks good.
- **Film in a VM when there is one**, see below. On the person's own Mac, say it before you film: the app takes the keys for as long as the film is, and the person should not type or click then.
- **Films stay out of the repo**, unless the person asks.

## Film it

`<skill>` is this skill's folder. It needs a Mac with Go and ffmpeg.

1. Write the script as `take.go`, in a folder outside the repo of the app:

   ```go
   package main

   import "app-demo.local/film"

   func init() {
   	go film.Take{}.Shoot(func(h film.Hand) {
   		h.Wait(600) // the cover
   		h.Type("da nang")
   		h.Wait(900) // time to read
   		h.Key("Backspace", 7)
   		h.Key("Down", 4)
   		h.Wait(600)
   	})
   }
   ```

   `<skill>/scripts/film/film.go` has all that a `Take` and a `Hand` can do, such as `Key("Cmd-K", 1)` and `Click(x, y)`.

2. Film it. The first argument is the folder with the `main` package of the app, in its own Go module. What comes after the background goes to the app:

   ```bash
   <skill>/scripts/shoot.sh <folder of the app> take.go film-1.mp4
   <skill>/scripts/shoot.sh <folder of the app> take.go film-2.mp4 photo.jpg -width 900
   ```

3. Open `film-1-sheet.png`, which has 12 frames of the film. Look for text that is cut off, a window of another app, and a step that did not happen. Then look at the first frame on its own, in full size.

4. Give the person the film. Say how long it is, and what is behind the window.

To change the film, change `take.go` and use a new name. It never writes over a film, as the person may like the last one.

## In a VM

With [VMPal](https://vmpal.app) and a macOS VM in it, nobody has to leave the mouse alone:

```bash
FILM_VM="<name of the VM>" <skill>/scripts/shoot.sh <folder of the app> take.go film-1.mp4
```

It builds the app here, runs it in the VM, and records there with the recorder of macOS (Cmd-Shift-5). Then it cuts the film out of the recording here, and removes its files from the VM.

- **Ask before you use a VM that others use too**, and look first whether it is free: `vmpal list`, then `vmpal exec "<VM>" -- /usr/bin/uptime`.
- **The film is as sharp as the VM's display**, and glass is real. What glides is a bit less smooth than on the Mac.
- **`none` does not work there.** For a see-through film, use the Mac.
- **Once for each VM:** press Cmd-Shift-5 in it. Choose to record the entire screen, and under Options a folder that is not the Desktop.
- **Do not run `screencapture` there.** It asks for a permission that only the person may give.

## Background

| Background | Write | File |
|---|---|---|
| Colors that go into each other | nothing, or `'#2a4dc7,#9e4dcc,#fa8c73'` | `.mp4` |
| One color | `'#101014'` | `.mp4` |
| A photo, which fills the frame | `photo.jpg` | `.mp4` |
| None: see-through around the window | `none` | `.mov` |

- **Pick the color for the window.** It has to stand out from the window in its look, dark or light.
- **Use a photo that the person gave you**, or one that is free to use. Ask when you do not know.
- **"No background" for X or another site:** these sites take no see-through film. Use one color, `'#000000'`, and say so.
- **Glass needs a background.** With `none`, it has nothing to blur and looks plain.

## When something is off

- **Glass is plain over a color or a photo too:** the terminal may not record the screen. The person can allow it in System Settings, Privacy & Security, Screen & System Audio Recording.
- **"do not fit on the screen":** set a smaller `Pad` in the `Take`, or start the app with a smaller window.
- **"no window came":** the app has more than one window, and none has the keys. Set the `Title` of the one to film in the `Take`.
- **"Somebody clicked or typed meanwhile":** a window that hides when it loses the keys closes then. Ask the person for a moment without the mouse, and film again.
- **A notification, or a window that is always on top, is in the film.** It was over the window while you filmed. Film it again.
- **The film does not show the pointer**, and there is no scrolling with the wheel. Use `Key("PageDown", 1)`.
- **The film is as sharp as the screen.** On a Retina screen it has twice the pixels.
