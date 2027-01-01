import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SHOOT = Path(__file__).resolve().parents[1] / "skills" / "app-demo" / "scripts" / "shoot.sh"

# Stands in for Go: it builds an app that prints what it was given.
GO = """#!/bin/sh
case $1 in
env) echo "$PWD/go.mod" ;;
build)
	for arg in "$@"; do
		case $arg in -overlay=*) cp "${arg#-overlay=}" "$SEEN" ;; esac
		[ "$last" = -o ] && out=$arg
		last=$arg
	done
	printf '#!/bin/sh\\necho "$FILM_OUT|$FILM_BACK|$*"\\n' >"$out"
	chmod +x "$out"
	;;
esac
"""


class TestShoot(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name).resolve()
        for name in ("bin", "app"):
            (self.dir / name).mkdir()
        (self.dir / "bin" / "go").write_text(GO)
        (self.dir / "bin" / "go").chmod(0o755)
        for name in ("app/go.mod", "app/go.sum", "take.go", "photo.jpg"):
            (self.dir / name).touch()

    def shoot(self, *args, **env):
        path = f"{self.dir / 'bin'}:{os.environ['PATH']}"
        return subprocess.run([SHOOT, *args], cwd=self.dir, capture_output=True, text=True,
                              env={**os.environ, "PATH": path, "SEEN": str(self.dir / "overlay.json"), **env})

    def test_what_the_app_gets(self):
        for name, args, want in [
            ("colors when nothing is said", [], "a.mp4|#2a4dc7,#9e4dcc,#fa8c73|"),
            ("one color", ["#101014"], "a.mp4|#101014|"),
            ("no background", ["none"], "a.mp4|none|"),
            ("a photo by its full path", ["photo.jpg"], "a.mp4|{dir}/photo.jpg|"),
            ("flags go to the app", ["none", "-width", "900"], "a.mp4|none|-width 900"),
        ]:
            with self.subTest(name):
                got = self.shoot("app", "take.go", "a.mp4", *args)
                self.assertEqual((got.returncode, got.stdout.strip()),
                                 (0, f"{self.dir}/" + want.format(dir=self.dir)), got.stderr)

    def test_the_folder_of_the_app_stays_as_it_is(self):
        self.shoot("app", "take.go", "a.mp4")
        self.assertEqual(sorted(p.name for p in (self.dir / "app").iterdir()), ["go.mod", "go.sum"])
        self.assertIn(f'"{self.dir}/app/zz_take.go": "{self.dir}/take.go"', (self.dir / "overlay.json").read_text())

    def test_it_says_how_to_use_it(self):
        got = self.shoot("app")
        self.assertEqual(got.returncode, 1)
        self.assertIn("shoot.sh <folder of the app> <take.go> <film>", got.stdout)

    def test_a_vm_film_never_replaces_one(self):
        (self.dir / "a.mp4").write_text("the last film")
        got = self.shoot("app", "take.go", "a.mp4", FILM_VM="Test")
        self.assertEqual((got.returncode, (self.dir / "a.mp4").read_text()), (1, "the last film"))


if __name__ == "__main__":
    unittest.main()
