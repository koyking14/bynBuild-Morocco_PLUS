from PIL import Image, ImageDraw
import math
S = 1024
im = Image.new('RGB', (S, S), (193, 39, 45))
d = ImageDraw.Draw(im)
c, R = S // 2, S * 0.30
pts = [(c + R * math.sin(2 * math.pi * i / 5), c - R * math.cos(2 * math.pi * i / 5) - S * 0.03) for i in range(5)]
d.line([pts[i] for i in [0, 2, 4, 1, 3, 0]], fill=(0, 98, 51), width=int(S * 0.055), joint='curve')
b = S * 0.13
bx, by = S * 0.76, S * 0.76
d.ellipse([bx - b, by - b, bx + b, by + b], fill='white', outline=(0, 98, 51), width=int(S * 0.018))
d.regular_polygon((bx, by, b * 0.5), 5, fill=(20, 20, 20))
for n, s in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    im.resize((s, s), Image.LANCZOS).save(f'android/app/src/main/res/mipmap-{n}/ic_launcher.png')
