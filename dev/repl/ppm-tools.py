#!/usr/bin/env python3
"""PPM(P6) → PNG 转换 / 裁剪 / 文本带测量。

McCLIM 的 SDL2 后端不支持它自己的 bitmap 写出器，所以 REPL 侧只能抓 PPM
（见 climacs-tools.lisp 的 WRITE-PPM），看图再用这里的小工具转一下。

  ppm-tools.py convert  in.ppm out.png
  ppm-tools.py crop     in.ppm out.png X0 Y0 X1 Y1
  ppm-tools.py bands    in.ppm
"""
import struct
import sys
import zlib


def read_ppm(path):
    raw = open(path, 'rb').read()

    def token(i):
        while raw[i:i + 1].isspace():
            i += 1
        if raw[i:i + 1] == b'#':
            while raw[i:i + 1] not in (b'\n', b''):
                i += 1
            return token(i)
        j = i
        while not raw[j:j + 1].isspace():
            j += 1
        return raw[i:j], j

    magic, i = token(0)
    width, i = token(i)
    height, i = token(i)
    _, i = token(i)
    i += 1
    if magic != b'P6':
        raise SystemExit('只支持 P6，得到 %r' % magic)
    return int(width), int(height), raw[i:]


def chunk(kind, data):
    return (struct.pack('>I', len(data)) + kind + data
            + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff))


def write_png(path, width, height, rows):
    png = (b'\x89PNG\r\n\x1a\n'
           + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0))
           + chunk(b'IDAT', zlib.compress(b''.join(rows), 6))
           + chunk(b'IEND', b''))
    open(path, 'wb').write(png)
    return len(png)


def convert(src, dst, box=None):
    width, height, pixels = read_ppm(src)
    x0, y0, x1, y1 = box or (0, 0, width, height)
    rows = [b'\x00' + pixels[(y * width + x0) * 3:(y * width + x1) * 3]
            for y in range(y0, y1)]
    size = write_png(dst, x1 - x0, y1 - y0, rows)
    print('%s %sx%s %s 字节' % (dst, x1 - x0, y1 - y0, size))


def bands(src):
    """按行统计墨迹，把连续有墨迹的行并成一条「文本带」——用来判断画了几行。"""
    width, height, pixels = read_ppm(src)
    groups = []
    current = None
    for y in range(height):
        row = pixels[y * width * 3:(y + 1) * width * 3]
        dark = 0
        yellow = 0
        for x in range(width):
            r, g, b = row[x * 3], row[x * 3 + 1], row[x * 3 + 2]
            if r < 160 and g < 160 and b < 160:
                dark += 1
            if r > 180 and g > 180 and b < 120:
                yellow += 1
        if dark:
            if current is None:
                current = [y, y, dark, yellow]
            else:
                current[1] = y
                current[2] += dark
                current[3] = max(current[3], yellow)
        elif current:
            groups.append(current)
            current = None
    if current:
        groups.append(current)
    print('起 止 高 暗像素 黄底')
    for g in groups:
        print('  %5d %5d %5d %7d %5d' % (g[0], g[1], g[1] - g[0] + 1, g[2], g[3]))
    print('共 %d 条文本带' % len(groups))


if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'convert':
        convert(sys.argv[2], sys.argv[3])
    elif cmd == 'crop':
        convert(sys.argv[2], sys.argv[3], tuple(map(int, sys.argv[4:8])))
    elif cmd == 'bands':
        bands(sys.argv[2])
    else:
        raise SystemExit(__doc__)
