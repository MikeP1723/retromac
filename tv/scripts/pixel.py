#!/usr/bin/env python3
"""Prints the colour at the centre of an 8-bit RGB or RGBA PNG as 'r g b': the average of a strip 41 pixels
tall, since the Old TV look draws dark lines across the picture. No libraries beyond Python's own."""
import struct, sys, zlib

data = open(sys.argv[1], "rb").read()
pos, chunks, header = 8, [], None
while pos < len(data):
    length, kind = struct.unpack(">I4s", data[pos:pos + 8])
    body = data[pos + 8:pos + 8 + length]
    if kind == b"IHDR": header = struct.unpack(">IIBBBBB", body)
    if kind == b"IDAT": chunks.append(body)
    pos += 12 + length
width, height, depth, colour = header[:4]
assert depth == 8 and colour in (2, 6), "only 8-bit RGB or RGBA"
bpp = 3 if colour == 2 else 4
raw, stride = zlib.decompress(b"".join(chunks)), width * bpp
previous, target, strip = bytearray(stride), height // 2 + 20, []
x = (width // 2) * bpp
for row in range(target + 1):
    start = row * (stride + 1)
    kind, line = raw[start], bytearray(raw[start + 1:start + 1 + stride])
    for i in range(stride):
        left = line[i - bpp] if i >= bpp else 0
        up, corner = previous[i], previous[i - bpp] if i >= bpp else 0
        if kind == 1: line[i] = (line[i] + left) & 255
        elif kind == 2: line[i] = (line[i] + up) & 255
        elif kind == 3: line[i] = (line[i] + (left + up) // 2) & 255
        elif kind == 4:
            p = left + up - corner
            a, b, c = abs(p - left), abs(p - up), abs(p - corner)
            line[i] = (line[i] + (left if a <= b and a <= c else up if b <= c else corner)) & 255
    previous = line
    if row >= target - 40: strip.append(line[x:x + 3])
print(*(sum(pixel[i] for pixel in strip) // len(strip) for i in range(3)))
