from PIL import Image, ImageDraw
from collections import deque

input_path = '/Users/kenmotomitsu/Downloads/Projects/Xicar Driver/images/driver logo.png'
output_path = '/Users/kenmotomitsu/Downloads/Projects/Xicar Driver/images/driver logo_no_bg.png'

img = Image.open(input_path).convert('RGBA')
pixels = img.load()
w, h = img.size
print(f'Size: {w}x{h}')

# Flood fill from ALL edges to find only the OUTER white background
# This preserves the white "X" inside the blue rounded rectangle
WHITE_THRESHOLD = 240
visited = set()
to_clear = set()
queue = deque()

def is_white_ish(x, y):
    r, g, b, a = pixels[x, y]
    return r > WHITE_THRESHOLD and g > WHITE_THRESHOLD and b > WHITE_THRESHOLD

# Seed from all edge pixels
for x in range(w):
    if is_white_ish(x, 0):
        queue.append((x, 0))
    if is_white_ish(x, h - 1):
        queue.append((x, h - 1))
for y in range(h):
    if is_white_ish(0, y):
        queue.append((0, y))
    if is_white_ish(w - 1, y):
        queue.append((w - 1, y))

# BFS flood fill — only spread to adjacent white pixels
while queue:
    x, y = queue.popleft()
    if (x, y) in visited:
        continue
    if x < 0 or x >= w or y < 0 or y >= h:
        continue
    if not is_white_ish(x, y):
        continue
    visited.add((x, y))
    to_clear.add((x, y))
    queue.append((x + 1, y))
    queue.append((x - 1, y))
    queue.append((x, y + 1))
    queue.append((x, y - 1))

print(f'Flood fill found {len(to_clear)} outer white pixels to remove')

# Make those pixels transparent
for (x, y) in to_clear:
    r, g, b, a = pixels[x, y]
    pixels[x, y] = (r, g, b, 0)

# Trim to content bounding box
bbox = img.getbbox()
if bbox:
    print(f'Content bounding box: {bbox}')
    cropped = img.crop(bbox)
    print(f'Cropped size: {cropped.size}')
    cropped.save(output_path)
    print(f'Saved to: {output_path}')
else:
    print('No content found - saving full image')
    img.save(output_path)
