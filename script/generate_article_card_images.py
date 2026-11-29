#!/usr/bin/env python3
"""Rebuild article-only thumbnails from existing fallback images (ImageMagick required)."""
from pathlib import Path
import subprocess
source = Path(__file__).resolve().parents[1] / 'app/assets/images/fallbacks'
target = source / 'article_cards'
target.mkdir(exist_ok=True)
for original in sorted(source.glob('*.jpg')):
    subprocess.run(['magick', str(original), '-auto-orient', '-resize', '240x240^', '-gravity', 'center',
                    '-extent', '240x240', '-strip', '-quality', '82', str(target / (original.stem + '.webp'))], check=True)
print(f'{len(list(target.glob("*.webp")))} article thumbnails generated')
