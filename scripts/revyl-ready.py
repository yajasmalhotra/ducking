"""Start a Revyl iPhone simulator with the real Ducking keyboard ready in Practice."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
CLI = shutil.which("revyl") or str(Path.home() / ".revyl/bin/revyl")
APP = "com.yajasmalhotra.ducking"


def device(*args, session=None):
    command = [CLI, "--intent", "Prepare the iOS keyboard in a cloud simulator", "device", *args]
    if session:
        command += ["--session-id", session]
    result = subprocess.run(command, cwd=ROOT, text=True, stdout=subprocess.PIPE)
    if result.returncode:
        # Include the original refusal or failure notice for the operator.
        if result.stdout:
            print(result.stdout, flush=True)
        result.check_returncode()
    return result.stdout


def flatten(nodes):
    for node in nodes:
        yield node
        yield from flatten(node.get("children", []))


class Simulator:
    def __init__(self, session):
        self.session = session

    def action(self, *args):
        device(*args, session=self.session)
        time.sleep(0.7)

    def read(self):
        with tempfile.TemporaryDirectory() as tmp:
            file = Path(tmp) / "tree.json"
            device("hierarchy", "--out", str(file), session=self.session)
            self.nodes = list(flatten(json.loads(file.read_text())))
        frame = self.nodes[0]["frame"]
        self.width, self.height = frame["width"], frame["height"]

    def find(self, name):
        for node in self.nodes:
            if node.get("type") in ("Heading", "Application") or node.get("AXUniqueId") == "BackButton":
                continue
            label = (node.get("AXLabel") or "").split(",")[0].rstrip("…")
            if name not in (label, node.get("AXUniqueId"), node.get("placeholder")):
                continue
            box = node["frame"]
            x, y = box["x"] + box["width"]/2, box["y"] + box["height"]/2
            if 0 < x < self.width and 0 < y < self.height:
                return str(round(x)), str(round(y))
        return None

    def open_row(self, name, scroll=False):
        self.read()
        target = self.find(name)
        if not target and scroll:
            self.action("swipe", "--direction", "up", "--duration", "410",
                        "--x", str(round(self.width/2)), "--y", str(round(self.height*0.78)))
            self.read()
            target = self.find(name)
        if not target:
            if name == "Keyboards":
                self.action("tap", "--target", "Keyboards row with the count")
                return
            if name == "AddNewKeyboard":
                self.action("tap", "--target", "Add New Keyboard")
                return
            raise RuntimeError("Expected a visible control named " + name)
        self.action("tap", "--x", target[0], "--y", target[1])

    def setup(self):
        print("Checking the keyboard list in Settings", flush=True)
        self.action("launch", "com.apple.Preferences")
        time.sleep(2)
        self.open_row("General")
        self.open_row("Keyboard", scroll=True)
        self.open_row("Keyboards")
        self.read()
        if not self.find(APP + ".keyboard"):
            self.open_row("AddNewKeyboard")
            self.read()
            if not self.find("Ducking"):
                self.action("type", "--target", "Search field", "--text", "Ducking")
            self.open_row("Ducking")
            self.read()
            if not self.find(APP + ".keyboard"):
                raise RuntimeError("Ducking is missing from the enabled keyboard list")
        print("Opening Practice", flush=True)
        self.action("launch", APP)
        # Use the visible onboarding controls. Never seed synthetic tap offsets.
        self.read()
        if self.find("ducking.skipCalibration"):
            self.open_row("ducking.skipCalibration")
            self.read()
        if self.find("ducking.openPractice"):
            self.open_row("ducking.openPractice")
        self.open_row("ducking.practice")
        time.sleep(1)
        self.read()
        if self.find("shift"):
            globe = self.find("Next keyboard") or self.find("Switch keyboard")
            if not globe:
                raise RuntimeError("No keyboard switcher found")
            # A tap cycles through a device-dependent order (often Emoji).
            # Pick the named row in the system switcher instead.
            self.action("long-press", "--duration", "900", "--x", globe[0], "--y", globe[1])
            self.open_row("Ducking")
            time.sleep(2)
        result = json.loads(device("validation", "The Ducking app shows Practice and a QWERTY keyboard "
                                  "with a word suggestion bar, a blank spacebar and no menu covering it.",
                                  "--json", session=self.session))
        if not result.get("success") or result.get("step_output", {}).get("validation_result") is not True:
            raise RuntimeError("Could not confirm the keyboard in Practice")
        print("Ducking ready in Practice", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--session-id", help="Prepare an existing fresh Revyl iOS simulator")
    parser.add_argument("--device-model")
    parser.add_argument("--os-version")
    parser.add_argument("--build-version-id")
    parser.add_argument("--appearance", choices=["light", "dark"])
    args = parser.parse_args()
    session = args.session_id
    if not session:
        flags = ["--platform", "ios", "--json", "--open=false"]
        for name, value in vars(args).items():
            if value:
                flags.extend(["--" + name.replace("_", "-"), value])
        started = json.loads(device("start", *flags))
        session = started["session_id"]
        print(started["viewer_url"], flush=True)
        print("Stop with revyl device stop -s " + session, flush=True)
    try:
        Simulator(session).setup()
    except BaseException:
        if not args.session_id:
            print(device("stop", session=session))
        raise


if __name__ == "__main__":
    main()
