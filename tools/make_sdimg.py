#!/usr/bin/env python3
"""A FAT32 test image (MBR, one partition at LBA 2048) for the menu's simulation.

  python3 -I tools/make_sdimg.py OUT.img DIR [--spc 8] [--max N] [--synthetic]

DIR is copied in with its sub-folders (long names, 8.3 aliases). The image is only as
long as its last used sector (the model reads zeros past the end). It holds the user's
ROMs when DIR is the ROM folder: keep it in build/, never commit it.
"""
import argparse
import os
import struct

PART = 2048
RESERVED = 32


def alias_make(name, used, is_dir):
    base, ext = (name, '') if is_dir or '.' not in name else name.rsplit('.', 1)
    ok = lambda s: ''.join(c for c in s.upper() if c.isalnum() or c in '_-')
    b, e = ok(base)[:6] or 'FILE', ok(ext)[:3]
    n = 1
    while True:
        tail = '~%d' % n
        cand = (b[:8 - len(tail)] + tail).ljust(8) + e.ljust(3)
        if cand not in used:
            used.add(cand)
            return cand.encode('ascii')
        n += 1


def lfn_entries(name, short):
    csum = 0
    for c in short:
        csum = ((csum >> 1) | ((csum & 1) << 7)) + c & 0xFF
    u = name.encode('utf-16-le')
    chars = list(struct.unpack('<%dH' % (len(u) // 2), u)) + [0]
    chars += [0xFFFF] * (-len(chars) % 13)
    n = len(chars) // 13
    out = []
    for seq in range(n, 0, -1):
        c = chars[(seq - 1) * 13:seq * 13]
        e = struct.pack('<B5HBBB6HH2H', seq | (0x40 if seq == n else 0), *c[:5], 0x0F, 0, csum, *c[5:11], 0, *c[11:13])
        out.append(e)
    return out


class Image:
    def __init__(self, spc, clusters=70000):
        self.spc = spc
        self.nclu = clusters
        self.fatsz = -(-(clusters + 2) * 4 // 512)
        self.fat_lba = PART + RESERVED
        self.data_lba = self.fat_lba + 2 * self.fatsz
        self.total = self.data_lba + clusters * spc
        self.fat = {0: 0x0FFFFFF8, 1: 0x0FFFFFFF}
        self.data = {}                      # cluster -> bytes
        self.next = 2

    def alloc(self, nbytes):
        n = max(1, -(-nbytes // (self.spc * 512)))
        cl = list(range(self.next, self.next + n))
        self.next += n
        for a, b in zip(cl, cl[1:]):
            self.fat[a] = b
        self.fat[cl[-1]] = 0x0FFFFFFF
        return cl

    def store(self, content):
        cl = self.alloc(len(content))
        size = self.spc * 512
        for i, c in enumerate(cl):
            self.data[c] = content[i * size:(i + 1) * size].ljust(size, b'\0')
        return cl[0]

    def entry(self, short, attr, cluster, size):
        return struct.pack('<11sBBBHHHHHHHI', short, attr, 0, 0, 0, 0x4C21, 0x4C21, cluster >> 16, 0x4C21, 0x4C21,
                           cluster & 0xFFFF, size)

    def dir_from(self, host, parent_cluster, args, count):
        used, ents = set(), []
        for name in sorted(os.listdir(host), key=lambda s: (not os.path.isdir(os.path.join(host, s)), s.lower())):
            p = os.path.join(host, name)
            if os.path.isdir(p):
                is_dir, content = True, None
            else:
                if args.max and count[0] >= args.max:
                    continue
                count[0] += 1
                is_dir, content = False, open(p, 'rb').read()
            short = alias_make(name, used, is_dir)
            ents.append((name, short, is_dir, p, content))
        return ents

    def build_dir(self, host, parent, args, count, entries=None):
        ents = entries if entries is not None else self.dir_from(host, parent, args, count)
        # allocate this directory first so children can point to it
        raw_len = 64 + sum(32 * (len(lfn_entries(n, s)) + 1) for n, s, *_ in ents) + 32
        cl = self.alloc(raw_len)
        first = cl[0]
        size = self.spc * 512
        body = b''
        if parent is not None:
            body += self.entry(b'.          ', 0x10, first, 0) + self.entry(b'..         ', 0x10, parent if parent != 2 or False else 0, 0)
        for name, short, is_dir, p, content in ents:
            if is_dir:
                c = self.build_dir(p, first, args, count)
                fl, sz = 0x10, 0
            else:
                c = self.store(content) if content else 0
                fl, sz = 0x20, len(content)
            for e in lfn_entries(name, short):
                body += e
            body += self.entry(short, fl, c, sz)
        # extend the chain if the entries outgrew it
        need = -(-len(body) // size)
        while len(cl) < need:
            extra = self.alloc(1)[0]
            self.fat[cl[-1]] = extra
            cl.append(extra)
        for i, c in enumerate(cl):
            self.data[c] = body[i * size:(i + 1) * size].ljust(size, b'\0')
        return first

    def write(self, path):
        last = max(self.data) if self.data else 2
        end = self.data_lba + (last - 1) * self.spc
        buf = bytearray(end * 512)
        mbr = bytearray(512)
        mbr[446 + 4] = 0x0C
        struct.pack_into('<II', mbr, 446 + 8, PART, self.total - PART)
        mbr[510:512] = b'\x55\xAA'
        buf[0:512] = mbr
        bpb = bytearray(512)
        bpb[0:3] = b'\xEB\x58\x90'
        bpb[3:11] = b'MSWIN4.1'
        struct.pack_into('<HBHBHHBHHHIIIHHI', bpb, 11, 512, self.spc, RESERVED, 2, 0, 0, 0xF8, 0, 63, 255, PART,
                         self.total - PART, self.fatsz, 0, 0, 2)
        struct.pack_into('<HH', bpb, 48, 1, 6)
        bpb[66] = 0x29
        bpb[71:82] = b'TN9K SD    '
        bpb[82:90] = b'FAT32   '
        bpb[510:512] = b'\x55\xAA'
        buf[PART * 512:PART * 512 + 512] = bpb
        for k in range(2):
            base = (self.fat_lba + k * self.fatsz) * 512
            for c, v in self.fat.items():
                if base + 4 * c + 4 <= len(buf):
                    struct.pack_into('<I', buf, base + 4 * c, v)
                else:
                    buf.extend(bytes(base + 4 * c + 4 - len(buf)))
                    struct.pack_into('<I', buf, base + 4 * c, v)
        for c, d in self.data.items():
            off = (self.data_lba + (c - 2) * self.spc) * 512
            buf[off:off + len(d)] = d
        open(path, 'wb').write(buf)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out')
    ap.add_argument('dir')
    ap.add_argument('--spc', type=int, default=8)
    ap.add_argument('--max', type=int, default=0, help='most files to copy')
    a = ap.parse_args()
    img = Image(a.spc)
    root = img.build_dir(a.dir, None, a, [0])
    assert root == 2
    img.write(a.out)
    print('%s: %d clusters used, spc %d, %d bytes' % (a.out, img.next - 2, a.spc, os.path.getsize(a.out)))


if __name__ == '__main__':
    main()
