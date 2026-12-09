#!/usr/bin/env python3
"""SPI flash image for intv_tn9k_mem: the system ROMs and one cartridge.

  python3 -I tools/make_flash.py --ref REF --bios DIR [--menu MENU.asm] [GAME.int] OUT.bin

The cartridge is laid out by Miasmark's mapper model (REF/tools/intv_mapper.py,
MIT: its CRC table of known cartridges, the default map otherwise), so the
board answers the same addresses as their core. Output: $20000 big-endian
words (256 KB), the PSRAM layout of src/tn9k/intv_tn9k_mem.sv:

  $00000-$00FFF  EXEC (DIR/exec.bin, 8 KB, big-endian words)
  $01000-$017FF  GROM (DIR/grom.bin, 2 KB, one byte per word)
  $01800-$01801  page map, bit n: CPU $n800-$nFFF is cartridge ROM
  $01802         magic $4956
  $01803         magic $4D45 (a menu is present), $01804-$01805 its page map
  $02000-$02FFF  menu EXEC (what the CPU runs at $1000 in menu mode)
  $10000-$1FFFF  cartridge word for CPU address A at $10000 + A
  $20000-$2FFFF  menu cartridge word for CPU address A at $20000 + A

The image holds the user's ROMs: it is written to build/ and never committed.
Paged (bank-switched) cartridges and cartridge RAM are not supported yet;
the tool says so.
"""
import argparse
import os
import struct
import sys

MAGIC = 0x4956
WORDS = 0x30000
MENU_MAGIC = 0x4D45


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', required=True, help='openFPGA-Intellivision checkout')
    ap.add_argument('--bios', required=True, help='directory with exec.bin and grom.bin')
    ap.add_argument('--menu', help='menu program (CP1610 assembly, ROMW 10)')
    ap.add_argument('--tables', action='store_true', help='put the cartridge tables at the menu cartridge $5000')
    ap.add_argument('image', nargs='?', help='cartridge image (.int / .bin), optional')
    ap.add_argument('out')
    a = ap.parse_args()

    tools = os.path.join(a.ref, 'tools')
    sys.path.insert(0, tools)
    sys.path.insert(0, os.path.join(tools, 'mapper'))
    import intv_mapper as im
    m = im.m

    exe = open(os.path.join(a.bios, 'exec.bin'), 'rb').read()
    grom = open(os.path.join(a.bios, 'grom.bin'), 'rb').read()
    if len(exe) != 8192 or len(grom) != 2048:
        sys.exit('exec.bin must be 8192 bytes and grom.bin 2048 (got %d, %d)' % (len(exe), len(grom)))

    page_map, warn = 0, []
    space, words, crc, lid, hit = [0xFFFF] * 0x10000, [], 0, 0, False
    if a.image:
        tab = im.Tables(a.ref)
        data, words, crc = im.load(a.image)
        cart, lid, flags, hit = tab.model(words, crc)
        cart.reset()
        space = cart.rom_space()
        for p in range(m.NPAGES):
            e = m.decode_page_entry(cart.pt[p])
            if e['kind'] == m.KIND_ROM:
                page_map |= 1 << p
                if e['paged']:
                    warn.append('$%04X: paged ROM (bank switching not supported, page 0 only)' % (p * m.PAGE_WORDS))
            elif e['kind'] != m.KIND_NONE:
                warn.append('$%04X: cartridge RAM (not supported: writes are dropped)' % (p * m.PAGE_WORDS))

    out = [0xFFFF] * WORDS
    out[0:4096] = struct.unpack('>4096H', exe)
    out[0x1000:0x1800] = list(grom)
    out[0x1800] = page_map & 0xFFFF
    out[0x1801] = page_map >> 16
    out[0x1802] = MAGIC
    out[0x10000:0x20000] = space

    if a.menu:
        import as1610
        prog = as1610.assemble(open(a.menu, encoding='utf-8').read(), 10)
        mmap, mcart = 0, [0xFFFF] * 0x10000
        for addr, w in prog.words.items():
            if 0x1000 <= addr <= 0x1FFF:
                out[0x2000 + addr - 0x1000] = w & 0x3FF
            elif addr >= 0x5000:
                mcart[addr] = w & 0xFFFF
                mmap |= 1 << (addr >> 11)
            else:
                sys.exit('menu word at $%04X: not in the EXEC slot or the cartridge window' % addr)
        mmap |= 3 << 12                  # $6000-$6FFF: the sector buffer (PSRAM, read/write)
        if a.tables:
            sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
            import menu_tables
            for addr, w in menu_tables.table_words(a.ref).items():
                mcart[addr] = w
                mmap |= 1 << (addr >> 11)
        out[0x1803] = MENU_MAGIC
        out[0x1804] = mmap & 0xFFFF
        out[0x1805] = mmap >> 16
        out[0x20000:0x30000] = mcart
        print('  menu %s: page map %08X' % (os.path.basename(a.menu), mmap))

    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, 'wb') as f:
        f.write(struct.pack('>%dH' % WORDS, *out))

    ranges, start = [], None
    for p in range(m.NPAGES + 1):
        on = p < m.NPAGES and page_map >> p & 1
        if on and start is None:
            start = p
        if not on and start is not None:
            ranges.append('$%04X-$%04X' % (start * m.PAGE_WORDS, p * m.PAGE_WORDS - 1))
            start = None
    print('%s: CRC %08X, %d words, %s layout %d' % (os.path.basename(a.image or 'no game'), crc, len(words),
                                                    'known' if hit else 'default', lid))
    print('  cartridge ROM at %s (page map %08X)' % (', '.join(ranges) or 'nowhere', page_map))
    for w in warn:
        print('  warning: ' + w)
    print('  wrote %s (%d bytes)' % (a.out, WORDS * 2))
    print('  UART report should show FW=%05X CK=%04X FB=%04X' % (WORDS, sum(out) & 0xFFFF, out[0]))


if __name__ == '__main__':
    main()
