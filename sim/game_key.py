#!/usr/bin/env python3
"""A game on Miasmark's model with a scripted key: does a press of N frames get through?
  python3 -I sim/game_key.py --ref REF --bios DIR GAME.int --press "frame:CODEHEX:frames,..." [--frames N]
Prints the BACKTAB text at a few frames."""
import argparse, os, sys

ap = argparse.ArgumentParser()
ap.add_argument("--ref", required=True)
ap.add_argument("--bios", required=True)
ap.add_argument("--press", default="")
ap.add_argument("--frames", type=int, default=400)
ap.add_argument("--shots", default="100,200,300,399")
ap.add_argument("game")
a = ap.parse_args()
tools = os.path.join(a.ref, "tools")
sys.path.insert(0, tools); sys.path.insert(0, os.path.join(tools, "mapper"))
import intv_mapper as im
import intv_system as isys
from cp1610 import CP1610

data, words, crc = im.load(a.game)
tab = im.Tables(a.ref)
cart, lid, flags, hit = tab.model(words, crc)
cart.reset()
exe = open(os.path.join(a.bios, "exec.bin"), "rb").read()
grom = open(os.path.join(a.bios, "grom.bin"), "rb").read()
import struct
exec_words = [w & 0x3FF for w in struct.unpack(">4096H", exe)]
bus = isys.SystemBus(exec_words, grom, cart, isys.FrameTiming(), "stic")
cpu = CP1610(bus=bus, buslog=False, timing="f")
presses = []
for it in filter(None, a.press.split(",")):
    f, c, n = it.split(":")
    presses.append((int(f), int(c, 16), int(n)))
shots = {int(x) for x in a.shots.split(",")}

def screen():
    rows = []
    for row in range(12):
        s = ""
        for col in range(20):
            w = bus.sysram[row * 20 + col]
            card = (w >> 3) & 0xFF
            s += chr(card + 32) if 0 <= card < 64 else "?"
        rows.append("|" + s + "|")
    return chr(10).join(rows)

last = -1
while cpu.cycle < a.frames * isys.FRAME:
    fr = cpu.cycle // isys.FRAME
    if fr != last:
        last = fr
        code = 0
        for f, c, n in presses:
            if f <= fr < f + n:
                code = c
        bus.pad = ((~code) & 0xFF, (~code) & 0xFF)
        if fr in shots:
            print("frame", fr, "pad", "%02X" % code); print(screen())
    cpu.step(); bus.boundary(cpu.cycle)
