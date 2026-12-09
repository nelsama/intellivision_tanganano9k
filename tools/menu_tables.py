"""The cartridge tables the menu looks a game up in (CPU $5000 in menu mode).

  $5000-$53FF  256 entries of 4 words: CRC-32 high, CRC-32 low, layout << 8 | flags,
               size in 256-word units (bit 15: TutorVision); layout 0 ends the table
  $5400-$57FF  32 layouts of 32 words: for each 2K-word CPU page, kind << 14 | ... |
               image page (kind 1 = ROM)

Both come from Miasmark's tables (openFPGA-Intellivision, MIT:
src/fpga/core/tables/cart_crc.hex and cart_layouts.hex).
"""
import os
import sys

CRCTAB = 0x5000
LAYTAB = 0x5400


def table_words(ref):
    """{CPU address: word} of both tables, read the way tools/intv_mapper.py does."""
    tools = os.path.join(ref, 'tools')
    sys.path.insert(0, tools)
    sys.path.insert(0, os.path.join(tools, 'mapper'))
    import intv_mapper as im
    tab = im.Tables(ref)
    if len(tab.crc) > 256 or len(tab.pages) > 32:
        raise SystemExit('cart tables are larger than the menu cartridge window (%d CRCs, %d layouts)'
                         % (len(tab.crc), len(tab.pages)))
    out = {}
    for i, e in enumerate(tab.crc):
        base = CRCTAB + 4 * i
        out[base] = e >> 48 & 0xFFFF
        out[base + 1] = e >> 32 & 0xFFFF
        out[base + 2] = e >> 16 & 0xFFFF
        out[base + 3] = e & 0xFFFF
    for n, page in enumerate(tab.pages):
        for p, v in enumerate(page):
            out[LAYTAB + 32 * n + p] = v & 0xFFFF
    return out
