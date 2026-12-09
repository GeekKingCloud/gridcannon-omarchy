"""Measure rendered ink in the smoke's item grabs (stdlib only: CI has no Pillow)."""
import struct
import zlib


def read_png(path):
    """Decode an 8-bit, non-interlaced RGB/RGBA PNG to (width, channels, rows of bytes)."""
    data = open(path, 'rb').read()
    assert data[:8] == b'\x89PNG\r\n\x1a\n' and data[12:16] == b'IHDR', path
    width, height, depth, colour, _, _, interlace = struct.unpack('>IIBBBBB', data[16:29])
    assert depth == 8 and colour in (2, 6) and not interlace, (path, depth, colour, interlace)
    pos, idat = 8, b''
    while pos < len(data):
        length, kind = struct.unpack('>I4s', data[pos:pos + 8])
        if kind == b'IDAT':
            idat += data[pos + 8:pos + 8 + length]
        pos += 12 + length
    n = 4 if colour == 6 else 3
    stride = width * n
    raw, rows, previous = zlib.decompress(idat), [], bytearray(stride)
    for y in range(height):
        kind, line = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            left = line[i - n] if i >= n else 0
            up, corner = previous[i], previous[i - n] if i >= n else 0
            if kind == 1:
                line[i] = (line[i] + left) & 255
            elif kind == 2:
                line[i] = (line[i] + up) & 255
            elif kind == 3:
                line[i] = (line[i] + (left + up) // 2) & 255
            elif kind == 4:
                p = left + up - corner
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - corner)
                line[i] = (line[i] + (left if pa <= pb and pa <= pc else up if pb <= pc else corner)) & 255
        rows.append(line)
        previous = line
    return width, n, rows


def ink(path):
    """Ink coverage 0..1 per pixel: alpha on a transparent grab, else distance from the corner colour."""
    width, n, rows = read_png(path)
    corner = rows[0][:n]
    if n == 4 and corner[3] == 0:
        return [[row[x * 4 + 3] / 255 for x in range(width)] for row in rows]
    return [[max(abs(row[x * n + c] - corner[c]) for c in range(3)) / 255 for x in range(width)] for row in rows]


def vertical_extent(grid, x0, x1, threshold=.35):
    """Top and bottom ink edges of columns x0..x1, sub-pixel by the coverage just outside each edge."""
    profile = [max(row[x0:x1], default=0) for row in grid]
    rows = [y for y, v in enumerate(profile) if v >= threshold]
    if not rows:
        return None
    top, bottom = rows[0], rows[-1]
    return (top - (profile[top - 1] if top else 0),
            bottom + 1 + (profile[bottom + 1] if bottom + 1 < len(profile) else 0))


def inked_columns(grid, threshold=.35):
    return [x for x in range(len(grid[0])) if any(row[x] >= threshold for row in grid)]


def components(grid, threshold=.35):
    """Bounding boxes (x0, y0, x1, y1, exclusive ends) of 8-connected ink, top-left first."""
    height, width, seen, boxes = len(grid), len(grid[0]), set(), []
    for y in range(height):
        for x in range(width):
            if grid[y][x] < threshold or (x, y) in seen:
                continue
            stack, box = [(x, y)], [x, y, x + 1, y + 1]
            seen.add((x, y))
            while stack:
                cx, cy = stack.pop()
                box = [min(box[0], cx), min(box[1], cy), max(box[2], cx + 1), max(box[3], cy + 1)]
                for nx in range(cx - 1, cx + 2):
                    for ny in range(cy - 1, cy + 2):
                        if 0 <= nx < width and 0 <= ny < height and (nx, ny) not in seen and grid[ny][nx] >= threshold:
                            seen.add((nx, ny))
                            stack.append((nx, ny))
            boxes.append(tuple(box))
    return sorted(boxes, key=lambda b: (b[1], b[0]))
