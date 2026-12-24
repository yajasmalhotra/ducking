"""Replay probe.tsv in an isolated, empty Android practice EditText."""
import argparse
import subprocess
import time
from pathlib import Path
from xml.etree import ElementTree

parser = argparse.ArgumentParser()
parser.add_argument("--serial")
parser.add_argument("--field", help="exact package:id/name of disposable practice EditText")
parser.add_argument("--rows", type=int, nargs=9, metavar="PX",
                    help="pixel centers Qx Qy Px Ax Ay Zx Zy SpaceY ShiftX on standard QWERTY")
parser.add_argument("--run", action="store_true", help="otherwise preview only")
args = parser.parse_args()
if args.run and not (args.serial and args.field and args.rows):
    parser.error("supply serial, field and rows to run")


def adb(*parts):
    return subprocess.check_output(["adb", "-s", args.serial, *map(str, parts)], timeout=12)


def read_field():
    # Never save or output the screen hierarchy.
    data = adb("exec-out", "uiautomator", "dump", "/dev/tty")
    xml = ElementTree.fromstring(data[:data.index(b"</hierarchy>")+12])
    matches = [n for n in xml.iter("node") if n.get("resource-id") == args.field
               and n.get("class") == "android.widget.EditText" and n.get("focused") == "true"
               and n.get("password") == "false"]
    if len(matches) != 1:
        raise RuntimeError("Expected focused practice field")
    return matches[0].get("text", "")


qx,qy,px,ax,ay,zx,zy,space,shift = args.rows or (0,0,9,1,1,2,2,3,0)
keys = {" ": (round((qx+px)/2),space)}
for letters,x,y in [("qwertyuiop",qx,qy),("asdfghjkl",ax,ay),("zxcvbnm",zx,zy)]:
    for i,c in enumerate(letters):
        keys[c] = round(x+i*(px-qx)/9),y
for line in Path(__file__).with_name("probe.tsv").read_text().splitlines():
    group,target,raw,_ = line.split("\t")
    if not args.run:
        print(group,raw,target)
        continue
    if read_field():
        raise RuntimeError("Practice field must start empty")
    for c in raw:
        if c.isupper():
            adb("shell","input","tap",shift,zy)
        adb("shell","input","tap",*keys[c.lower()])
    if read_field() != raw:
        raise RuntimeError("Unexpected input before space. Check layout and capitalization.")
    adb("shell","input","tap",*keys[" "])
    time.sleep(.25)
    result = read_field().strip()
    print(group,target,raw,"_",result,"0",sep="\t",flush=True)
    if read_field().strip() != result:
        raise RuntimeError("Practice field changed")
    adb("shell","input","keyevent","KEYCODE_MOVE_END")
    for _ in range(len(result)+3):
        if not read_field():
            break
        adb("shell","input","keyevent","KEYCODE_DEL")
