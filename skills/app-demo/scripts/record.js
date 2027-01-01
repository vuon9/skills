// record.js says where the button Record is, in the bar that Cmd-Shift-5 opens, for
// vmpal ui, which takes any screen as 1280 wide.
ObjC.import('CoreGraphics')
const windows = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(1, 0)))
const bar = windows.find(w => w.kCGWindowOwnerName == 'Screenshot' && w.kCGWindowBounds.Height < 200).kCGWindowBounds
const scale = 1280 / Math.max(...windows.map(w => w.kCGWindowBounds.Width)) // the widest window is the desktop
;[bar.X + bar.Width / 2 + 121 * bar.Width / 800, bar.Y + bar.Height / 2].map(n => Math.round(n * scale)).join(' ')
