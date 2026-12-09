#!/usr/bin/env python3
"""Runs a menu program (menu/*.asm) on Miasmark's CP1610 + STIC model with a model of
the SD card and of intv_tn9k_sd's registers, and prints the screen as text.

  python3 -I sim/menu_sim.py --ref REF --bios DIR menu/sdprobe.asm [--frames N]
         [--image sd.img] [--sdsc]

The program takes the place of the EXEC (CPU $1000, as intv_tn9k_mem's menu EXEC);
its words from $5000 up (if any) are the menu cartridge in the PSRAM
($020000 + address), read through the same port as the board's. The SD registers at
CPU $4000-$400F follow src/tn9k/intv_tn9k_sd.sv. Without --image the card holds a
generated sector (byte i of sector n = (7 i + n) & 255, ending in 55 AA for n = 0).
"""
import argparse
import os
import struct
import sys
import zlib


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ref", required=True)
    ap.add_argument("--bios", required=True)
    ap.add_argument("--frames", type=int, default=6)
    ap.add_argument("--image", help="raw SD card image (sector n at byte 512 n)")
    ap.add_argument("--sdsc", action="store_true", help="a byte-addressed (SDSC) card")
    ap.add_argument("--keys", default="", help='"frame:key:hold,..." keys up down left right sel')
    ap.add_argument("--verify", help="a game: check what the menu streamed to $010000 against the mapper")
    ap.add_argument("--tables", action="store_true", help="the menu cartridge holds the cartridge tables")
    ap.add_argument("--dump", action="store_true")
    ap.add_argument("--shots", type=int, default=0, help="print the screen every N frames")
    ap.add_argument("asm")
    a = ap.parse_args()

    tools = os.path.join(a.ref, "tools")
    sys.path.insert(0, tools)
    sys.path.insert(0, os.path.join(tools, "mapper"))
    import as1610
    import intv_system as isys
    from cp1610 import CP1610

    prog = as1610.assemble(open(a.asm, encoding="utf-8").read(), 10)
    for w in prog.warnings:
        print("warning:", w)
    exec_words = [0] * 4096
    cart_words = {}
    for addr, w in prog.words.items():
        if 0x1000 <= addr <= 0x1FFF:
            exec_words[addr - 0x1000] = w & 0x3FF
        elif addr >= 0x5000:
            cart_words[addr] = w
        else:
            sys.exit("word at $%04X: not in the EXEC slot or the cartridge window" % addr)

    img = open(a.image, "rb").read() if a.image else None
    if a.tables:
        sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
        import menu_tables
        cart_words.update(menu_tables.table_words(a.ref))
    KEYS = {"up": 0x04, "down": 0x01, "left": 0x08, "right": 0x02, "sel": 0xA0}
    script = []
    for item in filter(None, a.keys.split(",")):
        f, k, h = item.split(":")
        script.append((int(f), KEYS[k], int(h)))

    class Card:
        """An SD card in SPI mode: what the SV bench's model does."""
        def __init__(self):
            self.cs = False
            self.q = []
            self.cmd = []
            self.app = False
            self.ready = False
            self.tries = 0
            self.sdhc = not a.sdsc
            self.log = []

        def sector(self, n):
            if img is not None:
                return img[512 * n:512 * n + 512].ljust(512, b"\0")
            b = bytearray((7 * i + n) & 255 for i in range(512))
            if n == 0:
                b[510], b[511] = 0x55, 0xAA
            return bytes(b)

        def xfer(self, tx):
            rx = self.q.pop(0) if self.q else 0xFF
            if not self.cs:
                return 0xFF
            if not self.cmd and (tx & 0xC0) != 0x40:
                return rx
            self.cmd.append(tx)
            if len(self.cmd) == 6:
                self.do(self.cmd)
                self.cmd = []
            return rx

        def do(self, c):
            idx = c[0] & 0x3F
            arg = struct.unpack(">I", bytes(c[1:5]))[0]
            self.log.append((idx, arg))
            self.q.append(0xFF)
            if self.app:
                self.app = False
                if idx == 41:
                    if self.tries >= 3:
                        self.ready = True
                        self.q.append(0)
                    else:
                        self.tries += 1
                        self.q.append(1)
                else:
                    self.q.append(4)
            elif idx == 0:
                self.q.append(1)
            elif idx == 8:
                self.q += [1, 0, 0, 1, 0xAA]
            elif idx == 55:
                self.app = True
                self.q.append(0 if self.ready else 1)
            elif idx == 58:
                self.q += [0, 0xC0 if self.sdhc else 0x80, 0xFF, 0x80, 0]
            elif idx == 17:
                sec = arg if self.sdhc else arg >> 9
                if not self.sdhc and arg & 511:
                    self.q.append(4)
                else:
                    self.q += [0, 0xFF, 0xFF, 0xFE] + list(self.sector(sec)) + [0xDE, 0xAD]
            else:
                self.q.append(4)

    class MenuCart:
        """The cartridge port as intv_tn9k_mem presents it in menu mode."""
        def __init__(self):
            self.card = Card()
            self.mem = {}                   # PSRAM words, menu cartridge ($020000 + A)
            self.game = {}                  # PSRAM $010000 + A: what the menu streamed for the game
            self.nocrc_blocks = 0
            self.mem.update(cart_words)
            self.rx = 0xFF
            self.slow = 1
            self.dma = 0
            self.crc = 0
            self.lim = 0xFFFFFFFF
            self.ramcfg = 0
            self.debug = 0
            self.map = 0
            self.launched = None
            self.sel = []

        def reset(self):
            self.card.cs = False

        def read(self, addr):
            if 0x4000 <= addr <= 0x400F:
                r = addr & 15
                if r == 0:
                    return self.rx
                if r == 1:
                    return (1 if self.card.cs else 0) | (self.slow << 1)    # never busy
                if r == 2:
                    return self.dma & 0xFFFF
                if r == 3:
                    return self.dma >> 16 & 31
                if r == 8:
                    return self.debug
                if r == 9:
                    return self.crc & 0xFFFF
                if r == 10:
                    return self.crc >> 16 & 0xFFFF
                return 0
            if (0x5000 <= addr <= 0x6FFF):
                return self.mem.get(addr, 0xFFFF)
            return None

        def write(self, addr, value, store=True):
            if not 0x4000 <= addr <= 0x400F:
                return
            r = addr & 15
            if r == 0:
                self.rx = self.card.xfer(value & 255)
            elif r == 1:
                self.card.cs = bool(value & 1)
                self.slow = value >> 1 & 1
            elif r == 2:
                self.dma = (self.dma & 0x1F0000) | (value & 0xFFFF)
            elif r == 3:
                self.dma = (self.dma & 0xFFFF) | (value & 31) << 16
            elif r == 4:
                data = bytes(self.card.q.pop(0) if self.card.q else 0xFF for _ in range(514))
                blk = data[:512]
                for i in range(256):
                    w = blk[2 * i] << 8 | blk[2 * i + 1]
                    if self.dma >= 0x20000:
                        self.mem[self.dma - 0x20000 + i] = w
                    elif self.dma >= 0x10000:
                        self.game[self.dma - 0x10000 + i] = w
                self.dma += 256
                if value & 1:
                    self.nocrc_blocks += 1
                else:
                    n = min(self.lim, 512)
                    self.crc = zlib.crc32(blk[:n], self.crc)
                    self.lim -= n
            elif r == 5:
                self.map = self.map & 0xFFFF0000 | value & 0xFFFF
            elif r == 6:
                self.map = self.map & 0xFFFF | (value & 0xFFFF) << 16
            elif r == 7:
                self.launched = self.map
            elif r == 8:
                self.debug = value & 0xFFFF
            elif r == 11:
                self.crc = 0
                self.lim = 0xFFFFFFFF
            elif r == 14:
                self.ramcfg = value & 0xFFFF
            elif r == 12:
                self.lim = self.lim & 0xFFFF0000 | value & 0xFFFF
            elif r == 13:
                self.lim = self.lim & 0xFFFF | (value & 0xFFFF) << 16

    grom = open(os.path.join(a.bios, "grom.bin"), "rb").read()
    cart = MenuCart()
    bus = isys.SystemBus(exec_words, grom, cart, isys.FrameTiming(), "none")
    cpu = CP1610(bus=bus, buslog=False, timing="f")
    def screen():
        rows = []
        for row in range(12):
            s = ""
            for col in range(20):
                w = bus.sysram[row * 20 + col]
                card = (w >> 3) & 0xFF
                s += chr(card + 32) if 0 <= card < 64 and w & 0x800 == 0 else "?"
            rows.append("|" + s + "|")
        return chr(10).join(["+" + "-" * 20 + "+"] + rows + ["+" + "-" * 20 + "+"])

    last_frame = -1
    while cpu.cycle < a.frames * isys.FRAME and cart.launched is None:
        fr = cpu.cycle // isys.FRAME
        if fr != last_frame:
            last_frame = fr
            code = 0
            for f, k, h in script:
                if f <= fr < f + h:
                    code = k
            bus.pad = ((~code) & 0xFF, (~code) & 0xFF)
            if a.shots and fr % a.shots == 0:
                print("frame", fr)
                print(screen())
        cpu.step()
        bus.boundary(cpu.cycle)

    print("%d frames, %d cycles, PC=%04X, SD debug register %04X%s" % (
        cpu.cycle // isys.FRAME, cpu.cycle, cpu.r[7], cart.debug,
        "" if cart.launched is None else ", LAUNCH map %08X" % cart.launched))
    print("card commands:", " ".join("%d:%X" % c for c in cart.card.log))
    print(screen())
    if a.dump:
        for name, ad in (("V_LAY", 0x348), ("V_NSEC", 0x345), ("V_T", 0x34C), ("V_K", 0x34A), ("V_P", 0x349),
                         ("V_OFF", 0x34B), ("V_CNT", 0x315), ("V_T2", 0x34D), ("V_SZH", 0x336), ("V_SZL", 0x337)):
            print("%s=%04X" % (name, bus.sysram[ad - 0x200]), end=" ")
        print()
    if a.verify and cart.launched is not None:
        import intv_mapper as im
        tab = im.Tables(a.ref)
        data, words, crc = im.load(a.verify)
        mcart, lid, flags, hit = tab.model(words, crc)
        mcart.reset()
        space = mcart.rom_space()
        bad = 0
        for addr in range(0x10000):
            if cart.launched >> (addr >> 11) & 1:
                got = cart.game.get(addr)
                if got is not None and got != space[addr]:
                    bad += 1
                    if bad < 6:
                        print("MISMATCH $%04X: streamed %04X, mapper %04X" % (addr, got, space[addr]))
                if got is None and space[addr] != 0xFFFF and (addr >> 11) < 32:
                    bad += 1
                    if bad < 6:
                        print("MISSING $%04X: mapper has %04X" % (addr, space[addr]))
        print("menu crc %08X lim %08X ram cfg %04X" % (cart.crc, cart.lim, cart.ramcfg))
        print("verify: CRC %08X layout %d (%s), map %08X, %d words streamed, %d no-CRC blocks, %d differences" % (
            crc, lid, "known" if hit else "default", cart.launched, len(cart.game), cart.nocrc_blocks, bad))


if __name__ == "__main__":
    main()
