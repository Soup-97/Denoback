#!/usr/bin/env python3
"""Generates the Denoback logos as SVG. Usage: python3 Branding/generate.py"""
import os
HERE = os.path.dirname(os.path.abspath(__file__))
TOP, BOTTOM = "#2FA866", "#1A7442"   # gradient in Denofy green
INK = "#14231B"

# The mascot: a little lizard peeking over a wallpaper (a card with mountains and a sun).
# Everything sits in a 512×512 square; eye, smile and landscape are cut out
# so the background color shows through.
SHAPES = """
  <g fill="#fff">
    <path d="M168 238 C150 150 200 82 290 80 C370 78 418 120 414 172 C411 212 384 238 340 238 Z"/>
    <circle cx="190" cy="106" r="32"/>
    <circle cx="152" cy="152" r="31"/>
    <circle cx="146" cy="204" r="28"/>
    <circle cx="206" cy="170" r="52"/>
  </g>
"""
CARD = '<rect x="88" y="262" width="336" height="190" rx="44" fill="#fff"/>'
HANDS = """
  <g fill="#fff">
    <circle cx="206" cy="258" r="26"/>
    <circle cx="330" cy="258" r="26"/>
  </g>
"""
CUTS = """
  <rect x="0" y="238" width="512" height="16" fill="#000"/>
  <circle cx="326" cy="150" r="31" fill="#000"/>
  <path d="M344 204 Q376 220 402 194" fill="none" stroke="#000" stroke-width="13" stroke-linecap="round"/>
  <path d="M120 424 L196 344 Q204 336 212 344 L250 384 L298 326 Q306 317 314 326 L392 414 L392 424 Z"
        fill="#000" stroke="#000" stroke-width="14" stroke-linejoin="round"/>
  <circle cx="168" cy="322" r="19" fill="#000"/>
"""
HIGHLIGHT = '<circle cx="337" cy="140" r="10" fill="#fff"/>'

def mark(fill, idx):
    """The mascot in one color, cut-outs transparent."""
    return f"""
  <mask id="m{idx}" maskUnits="userSpaceOnUse" x="0" y="0" width="512" height="512">
    <g>{SHAPES}</g>
    <g>{CARD}</g>
    {CUTS}
    <g>{HANDS}</g>
    {HIGHLIGHT}
  </mask>
  <rect width="512" height="512" fill="{fill}" mask="url(#m{idx})"/>"""

GRAD = f"""<linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="{TOP}"/><stop offset="1" stop-color="{BOTTOM}"/></linearGradient>"""

def write(name, body, viewbox="0 0 512 512"):
    with open(os.path.join(HERE, name), "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{viewbox}">\n{body}\n</svg>\n')

# App icon: gradient rounded square, white mascot (margin like macOS icons: 100/1024)
icon = f"""  <defs>{GRAD}</defs>
  <rect x="50" y="50" width="412" height="412" rx="92" fill="url(#bg)"/>
  <g transform="translate(256 256) scale(0.78) translate(-256 -262)">{mark("#fff", 1)}</g>"""
write("icon.svg", icon)

# Full bleed (e.g. web, maskable): no margin
write("icon-square.svg", f"""  <defs>{GRAD}</defs>
  <rect width="512" height="512" fill="url(#bg)"/>
  <g transform="translate(256 256) scale(0.72) translate(-256 -262)">{mark("#fff", 1)}</g>""")

write("mark.svg", f"  <defs>{GRAD}</defs>{mark('url(#bg)', 1)}")
write("mark-dark.svg", mark(INK, 1))
write("mark-white.svg", mark("#fff", 1))

# Wordmark like Denofy: mascot left, name right
write("logo.svg", f"""  <defs>{GRAD}</defs>
  <g transform="translate(0 0) scale(0.25)">{mark('url(#bg)', 1)}</g>
  <text x="132" y="86" font-family="-apple-system, 'SF Pro Display', Helvetica, Arial, sans-serif"
        font-size="68" font-weight="bold" letter-spacing="-1.5" fill="{INK}">Denoback</text>""",
      viewbox="0 0 470 128")
print("ok")
