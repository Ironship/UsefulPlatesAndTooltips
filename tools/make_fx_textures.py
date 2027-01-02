"""Generates procedural animated school fill textures and FX/particle sprites.

    python tools/make_fx_textures.py

Outputs:
  - Core/Textures/Fill/Fill_fx_*.tga  (seamless 128x64 school fill textures for Core/Looks.lua & Core/BarFX.lua)
  - Core/Textures/FX/*.tga            (crisp particle/rim/glow/shard/plus/leaf/star/skull sprites for Core/BarFX.lua)

Pure Python standard library (uncompressed 32-bit TGA, top-left origin).
Visual FX concepts and glassy bubble formula adapted from
Smooth Animated Bars (MIT License, Copyright (c) 2026 Jordan, see Core/LICENSE-SmoothAnimatedBars.txt).
"""
import math
import os
import struct

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
FILL_OUT = os.path.join(ROOT, "Core", "Textures", "Fill")
FX_OUT = os.path.join(ROOT, "Core", "Textures", "FX")


def clamp(v, lo=0.0, hi=1.0):
    if v < lo:
        return lo
    if v > hi:
        return hi
    return v


def smoothstep(a, b, x):
    if b == a:
        return 0.0
    t = clamp((x - a) / (b - a))
    return t * t * (3.0 - 2.0 * t)


def save_tga(directory, filename, w, h, fn):
    os.makedirs(directory, exist_ok=True)
    data = bytearray(w * h * 4)
    idx = 0
    for y in range(h):
        for x in range(w):
            out = fn(x, y, w, h)
            if len(out) == 4:
                rr, gg, bb, aa = out
            else:
                rr = gg = bb = out[0]
                aa = out[1]
            data[idx] = int(round(clamp(bb) * 255))
            data[idx + 1] = int(round(clamp(gg) * 255))
            data[idx + 2] = int(round(clamp(rr) * 255))
            data[idx + 3] = int(round(clamp(aa) * 255))
            idx += 4
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x28)
    with open(os.path.join(directory, filename), "wb") as f:
        f.write(header)
        f.write(data)


# ---------------------------------------------------------------------------
# Deterministic periodic 2D noise & seamless Voronoi helpers
# ---------------------------------------------------------------------------

def _hash2(ix, iy, seed):
    n = (ix * 374761393 + iy * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFFFF) / float(0xFFFFFF)


def pnoise(u, v, px, py, seed=1):
    """Periodic bilinear value noise on [0, 1)^2 with integer periods (px, py)."""
    x = (u % 1.0) * px
    y = (v % 1.0) * py
    ix = int(math.floor(x))
    iy = int(math.floor(y))
    fx = x - ix
    fy = y - iy
    sx = fx * fx * (3.0 - 2.0 * fx)
    sy = fy * fy * (3.0 - 2.0 * fy)
    x0 = ix % px
    x1 = (ix + 1) % px
    y0 = iy % py
    y1 = (iy + 1) % py
    n00 = _hash2(x0, y0, seed)
    n10 = _hash2(x1, y0, seed)
    n01 = _hash2(x0, y1, seed)
    n11 = _hash2(x1, y1, seed)
    nx0 = n00 + (n10 - n00) * sx
    nx1 = n01 + (n11 - n01) * sx
    return nx0 + (nx1 - nx0) * sy


def fbm(u, v, px, py, octaves=4, seed=1):
    total = 0.0
    amp = 0.5
    norm = 0.0
    for i in range(octaves):
        total += amp * pnoise(u, v, px << i, py << i, seed + i * 19)
        norm += amp
        amp *= 0.5
    return total / norm


def worley_edge(u, v, px, py, seed=7):
    """Returns (d1, d2 - d1) for periodic Voronoi cells: d2 - d1 is ~0 on cell borders."""
    x = (u % 1.0) * px
    y = (v % 1.0) * py
    ix = int(math.floor(x))
    iy = int(math.floor(y))
    d1 = 1e9
    d2 = 1e9
    for dy in (-1, 0, 1):
        cy = iy + dy
        wy = cy % py
        for dx in (-1, 0, 1):
            cx = ix + dx
            wx = cx % px
            ox = _hash2(wx, wy, seed)
            oy = _hash2(wx, wy, seed + 131)
            px_pt = cx + 0.12 + 0.76 * ox
            py_pt = cy + 0.12 + 0.76 * oy
            dist = math.hypot(x - px_pt, y - py_pt)
            if dist < d1:
                d2 = d1
                d1 = dist
            elif dist < d2:
                d2 = dist
    return d1, d2 - d1


# ---------------------------------------------------------------------------
# Seamless animated school fill textures (Core/Textures/Fill/Fill_fx_*.tga)
# ---------------------------------------------------------------------------

def tex_fx_flames(x, y, w, h):
    u = x / float(w)
    v = y / float(h)
    warp = fbm(u, v, 4, 2, octaves=3, seed=11) * 0.22
    n1 = fbm(u + warp, v * 1.0 - warp * 0.5, 6, 3, octaves=4, seed=23)
    n2 = fbm(u * 1.0 - warp * 0.6, v + 0.35, 8, 4, octaves=3, seed=47)
    ridge = 1.0 - abs(2.0 * n1 - 1.0)
    tongue = clamp(ridge ** 1.5 * 0.72 + n2 * 0.45)
    lum = 0.65 + 0.35 * smoothstep(0.35, 0.92, tongue)
    alpha = clamp(0.24 + 0.76 * smoothstep(0.18, 0.88, tongue))
    return lum, alpha


def tex_fx_nebula(x, y, w, h):
    u = x / float(w)
    v = y / float(h)
    wx = fbm(u, v, 4, 2, octaves=3, seed=53)
    wy = fbm(u + 0.4, v + 0.2, 4, 2, octaves=3, seed=71)
    swirl = fbm(u + (wx - 0.5) * 0.32, v + (wy - 0.5) * 0.32, 4, 2, octaves=4, seed=89)
    vein = 1.0 - abs(2.0 * swirl - 1.0)
    val = clamp(swirl * 0.52 + (vein ** 2.0) * 0.62)
    lum = 0.55 + 0.45 * smoothstep(0.32, 0.92, val)
    alpha = clamp(0.26 + 0.74 * smoothstep(0.16, 0.85, val))
    return lum, alpha


def tex_fx_caustics(x, y, w, h):
    u = x / float(w)
    v = y / float(h)
    warp = (fbm(u, v, 4, 2, octaves=2, seed=101) - 0.5) * 0.08
    _, e1 = worley_edge(u + warp, v - warp, 6, 3, seed=107)
    _, e2 = worley_edge(u - warp * 0.7 + 0.17, v + warp + 0.31, 8, 4, seed=149)
    web1 = 1.0 - smoothstep(0.0, 0.16, e1)
    web2 = 1.0 - smoothstep(0.0, 0.18, e2)
    web = clamp(web1 * 0.78 + web2 * 0.48)
    base = fbm(u, v, 4, 2, octaves=3, seed=173) * 0.32
    lum = 0.68 + 0.32 * web
    alpha = clamp(0.22 + base + 0.72 * web)
    return lum, alpha


def tex_fx_frost(x, y, w, h):
    u = x / float(w)
    v = y / float(h)
    d1, edge = worley_edge(u, v, 8, 4, seed=211)
    facet = 1.0 - smoothstep(0.0, 0.11, edge)
    glint = smoothstep(0.58, 0.95, 1.0 - d1)
    sheen = 0.5 + 0.5 * math.sin((u * 4.0 + v * 2.0) * math.pi * 2.0)
    val = clamp(facet * 0.82 + glint * 0.35 + sheen * 0.14)
    lum = 0.72 + 0.28 * val
    alpha = clamp(0.24 + 0.74 * val)
    return lum, alpha


def tex_fx_blood(x, y, w, h):
    u = x / float(w)
    v = y / float(h)
    wx = (fbm(u, v, 4, 2, octaves=3, seed=251) - 0.5) * 0.22
    n = fbm(u + wx, v + wx * 0.4, 5, 3, octaves=4, seed=277)
    d1, edge = worley_edge(u + wx * 0.4, v, 5, 3, seed=307)
    ribbon = 1.0 - abs(2.0 * n - 1.0)
    vein = 1.0 - smoothstep(0.0, 0.14, edge)
    val = clamp(ribbon * 0.55 + vein * 0.35 + (1.0 - d1) * 0.22)
    lum = 0.52 + 0.48 * smoothstep(0.25, 0.9, val)
    alpha = clamp(0.32 + 0.68 * smoothstep(0.15, 0.85, val))
    return lum, alpha


def tex_fx_cracks(x, y, w, h):
    u = x / float(w)
    v = y / float(h)
    _, e1 = worley_edge(u, v, 6, 3, seed=331)
    _, e2 = worley_edge(u + 0.23, v + 0.41, 10, 5, seed=359)
    crack1 = 1.0 - smoothstep(0.0, 0.08, e1)
    crack2 = 1.0 - smoothstep(0.0, 0.07, e2)
    glass = 0.38 + 0.24 * math.sin((v * 2.0 - 0.25) * math.pi)
    val = clamp(crack1 * 0.9 + crack2 * 0.55)
    lum = 0.72 + 0.28 * val
    alpha = clamp(glass * 0.45 + 0.78 * val)
    return lum, alpha


# ---------------------------------------------------------------------------
# FX / Particle sprites (Core/Textures/FX/*.tga)
# ---------------------------------------------------------------------------

def sprite_spark(x, y, w, h):
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    # Slightly elongated glowing ember/spark droplet
    dx = nx * 1.35
    dy = ny * 0.95
    r = math.hypot(dx, dy)
    core = math.exp(-r * r * 6.5)
    halo = math.exp(-r * r * 2.4) * 0.55
    alpha = clamp((core + halo) * (1.0 - smoothstep(0.72, 1.0, r)))
    return 1.0, alpha


def sprite_mote(x, y, w, h):
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    r = math.hypot(nx, ny)
    alpha = clamp(math.exp(-r * r * 3.8) * (1.0 - smoothstep(0.75, 1.0, r)))
    return 1.0, alpha


def sprite_plus(x, y, w, h):
    nx = abs((x + 0.5) / w * 2.0 - 1.0)
    ny = abs((y + 0.5) / h * 2.0 - 1.0)
    arm_w = 0.24
    arm_l = 0.74
    # Signed distance to rounded cross
    d_h = max(nx - arm_l, ny - arm_w)
    d_v = max(nx - arm_w, ny - arm_l)
    d = min(d_h, d_v)
    body = 1.0 - smoothstep(-0.04, 0.08, d)
    # Soft outer halo fading cleanly to 0 before texture borders + crisp inner core
    border_fade = 1.0 - smoothstep(0.78, 0.98, max(nx, ny))
    halo = (1.0 - smoothstep(0.0, 0.32, d)) * 0.35 * border_fade
    lum = 0.88 + 0.12 * (1.0 - smoothstep(0.0, 0.22, math.hypot(nx, ny)))
    return lum, clamp(max(body, halo))


def sprite_leaf(x, y, w, h):
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    # Rotate 35 degrees for graceful drifting leaf look
    ang = -0.6
    rx = nx * math.cos(ang) - ny * math.sin(ang)
    ry = nx * math.sin(ang) + ny * math.cos(ang)
    # Almond/leaf contour: wider in middle, tapered tips along rx in [-0.78, 0.78]
    t = rx / 0.78
    if abs(t) >= 1.0:
        return 1.0, 0.0
    half_w = 0.44 * math.sqrt(max(0.0, 1.0 - t * t)) * (1.0 - 0.18 * t)
    d = abs(ry) - half_w
    alpha = 1.0 - smoothstep(-0.04, 0.09, d)
    vein = 1.0 - smoothstep(0.0, 0.07, abs(ry))
    lum = 0.82 + 0.18 * vein
    return lum, clamp(alpha)


def sprite_star(x, y, w, h):
    nx = abs((x + 0.5) / w * 2.0 - 1.0)
    ny = abs((y + 0.5) / h * 2.0 - 1.0)
    r = math.hypot(nx, ny)
    # Sharp 4-point star flare
    ray_x = math.exp(-ny * 9.0) * math.exp(-nx * 2.2)
    ray_y = math.exp(-nx * 9.0) * math.exp(-ny * 2.2)
    core = math.exp(-r * r * 10.0)
    alpha = clamp((core * 0.95 + (ray_x + ray_y) * 0.85) * (1.0 - smoothstep(0.8, 1.0, r)))
    return 1.0, alpha


def sprite_shard(x, y, w, h):
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    # Asymmetric crystalline diamond/shard convex polygon (exact half-space SDF: zero border X-streaks)
    verts = [(0.0, -0.82), (0.46, -0.10), (0.14, 0.84), (-0.42, 0.12)]
    signed = -1e9
    for i in range(len(verts)):
        x1, y1 = verts[i]
        x2, y2 = verts[(i + 1) % len(verts)]
        ex, ey = x2 - x1, y2 - y1
        elen = math.hypot(ex, ey)
        sd = ((nx - x1) * ey - (ny - y1) * ex) / elen
        if sd > signed:
            signed = sd
    alpha = 1.0 - smoothstep(-0.04, 0.08, signed)
    # Bright specular edge highlight on one facet
    facet = 0.72 + 0.28 * smoothstep(-0.3, 0.35, nx - ny * 0.5)
    rim = (1.0 - smoothstep(0.0, 0.14, abs(signed))) * 0.25
    return clamp(facet + rim), clamp(alpha)


def sprite_bubble(x, y, w, h):
    """Glassy bubble adapted from Smooth Animated Bars (MIT): bottom-right transmission rim,
    faint interior body, top-left specular crescent, and bottom-right inner glint."""
    c = (w - 1) / 2.0
    dx = (x - c) / c
    dy = (y - c) / c
    d = math.hypot(dx, dy)
    lit = 0.55 + 0.45 * max(0.0, (dx + dy) / 1.41421356)
    ring = math.exp(-((d - 0.8) / 0.14) ** 2) * lit
    body = 0.2 * min(1.0, max(0.0, (0.8 - d) / 0.15))
    hl = math.exp(-(math.hypot((dx + 0.3) / 1.3, dy + 0.34) / 0.24) ** 2)
    glint = 0.7 * math.exp(-(math.hypot(dx - 0.4, dy - 0.38) / 0.12) ** 2)
    a = min(1.0, ring * 0.9 + body + hl + glint)
    if d > 0.95:
        a *= max(0.0, 1.0 - (d - 0.95) / 0.05)
    return 1.0, a


def sprite_rim(x, y, w, h):
    # Bright vertical crescent highlight peaking near u = 0.70, curving gently at top/bottom
    u = (x + 0.5) / float(w)
    v = (y + 0.5) / float(h) * 2.0 - 1.0
    curve = 0.70 - 0.14 * (v * v)
    dist = abs(u - curve)
    line = math.exp(-((dist / 0.12) ** 2))
    tail = smoothstep(0.05, curve, u) * (1.0 - smoothstep(curve, 0.98, u)) * 0.35
    vfade = 1.0 - 0.28 * (v * v)
    alpha = clamp((line + tail) * vfade)
    return 1.0, alpha


def sprite_glow(x, y, w, h):
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    r = math.hypot(nx, ny)
    alpha = clamp(((1.0 - smoothstep(0.0, 1.0, r)) ** 2.1))
    return 1.0, alpha


FILLS = [
    ("Fill_fx_flames.tga", 128, 64, tex_fx_flames),
    ("Fill_fx_nebula.tga", 128, 64, tex_fx_nebula),
    ("Fill_fx_caustics.tga", 128, 64, tex_fx_caustics),
    ("Fill_fx_frost.tga", 128, 64, tex_fx_frost),
    ("Fill_fx_blood.tga", 128, 64, tex_fx_blood),
    ("Fill_fx_cracks.tga", 128, 64, tex_fx_cracks),
]

def _sprite_skull_2d(x, y, w, h, pal):
    """Crisp stylized 2D skull sprite (64x64) with outer glow, angled eyes, glowing pupils, nose and teeth."""
    raw_nx = (x + 0.5) / w * 2.0 - 1.0
    raw_ny = (y + 0.5) / h * 2.0 - 1.0
    nx = raw_nx
    ny = raw_ny + 0.05  # shift slightly upward so jaw glow has full margin above bottom border

    # Cranium dome (upper rounded ellipse) + jaw box (lower tapered rectangle)
    cranium = math.hypot(nx / 0.68, (ny + 0.14) / 0.58) - 1.0
    jaw_w = 0.42 - max(0.0, ny - 0.18) * 0.16
    jaw_dx = abs(nx) - jaw_w
    jaw_dy = max(0.08 - ny, ny - 0.72)
    jaw = math.hypot(max(0.0, jaw_dx), max(0.0, jaw_dy)) + min(0.0, max(jaw_dx, jaw_dy)) - 0.08
    silhouette = min(cranium, jaw)

    body = 1.0 - smoothstep(-0.04, 0.05, silhouette)
    outline = (1.0 - smoothstep(0.0, 0.07, abs(silhouette))) * 0.85
    border_fade = 1.0 - smoothstep(0.80, 0.98, max(abs(raw_nx), abs(raw_ny)))
    outer_glow = (1.0 - smoothstep(0.0, 0.34, max(0.0, silhouette))) * 0.42 * border_fade

    shade = clamp(0.96 - (ny + 0.7) * 0.18 - (nx * nx) * 0.16)
    bm, ba = pal["body_mul"], pal["body_add"]
    rr = clamp(bm[0] * shade + ba[0])
    gg = clamp(bm[1] * shade + ba[1])
    bb = clamp(bm[2] * shade + ba[2])

    # Dark menacing angled eye sockets
    eye_l = math.hypot((nx + 0.25) / 0.17, (ny - 0.02 + (nx + 0.25) * 0.24) / 0.15)
    eye_r = math.hypot((nx - 0.25) / 0.17, (ny - 0.02 - (nx - 0.25) * 0.24) / 0.15)
    eyes = max(1.0 - smoothstep(0.78, 1.05, eye_l), 1.0 - smoothstep(0.78, 1.05, eye_r))
    pupil_l = math.exp(-(((nx + 0.24) / 0.065) ** 2 + ((ny - 0.02) / 0.065) ** 2))
    pupil_r = math.exp(-(((nx - 0.24) / 0.065) ** 2 + ((ny - 0.02) / 0.065) ** 2))
    pupils = clamp(pupil_l + pupil_r)

    # Inverted heart / triangle nasal cavity
    nose_h = clamp((ny - 0.14) / 0.20)
    nose_w = 0.02 + 0.11 * nose_h
    nose = (1.0 - smoothstep(nose_w - 0.025, nose_w + 0.025, abs(nx))) * smoothstep(0.11, 0.16, ny) * (1.0 - smoothstep(0.32, 0.37, ny))

    # Teeth grooves along lower jaw
    teeth_band = smoothstep(0.46, 0.51, ny) * (1.0 - smoothstep(0.70, 0.75, ny))
    tooth_gaps = 0.0
    for tx in (-0.20, 0.0, 0.20):
        tooth_gaps = max(tooth_gaps, 1.0 - smoothstep(0.022, 0.048, abs(nx - tx)))
    teeth_cut = teeth_band * tooth_gaps
    mouth_line = (1.0 - smoothstep(0.015, 0.04, abs(ny - 0.48))) * (1.0 - smoothstep(0.28, 0.36, abs(nx)))

    dark_cut = clamp(max(eyes, nose, teeth_cut * 0.92, mouth_line * 0.85))
    out_r, out_g, out_b = pal["outline"]
    glow_r, glow_g, glow_b = pal["glow"]

    if body > 0.01:
        dm, da, pp = pal["dark_mul"], pal["dark_add"], pal["pupil"]
        br = rr * (1.0 - dark_cut * dm[0]) + da[0] * dark_cut
        bg = gg * (1.0 - dark_cut * dm[1]) + da[1] * dark_cut
        bb2 = bb * (1.0 - dark_cut * dm[2]) + da[2] * dark_cut
        br = clamp(br + pupils * pp[0])
        bg = clamp(bg + pupils * pp[1])
        bb2 = clamp(bb2 + pupils * pp[2])
        edge_w = clamp(outline * 0.75)
        fr = br * (1.0 - edge_w) + out_r * edge_w
        fg = bg * (1.0 - edge_w) + out_g * edge_w
        fb = bb2 * (1.0 - edge_w) + out_b * edge_w
        fa = clamp(max(body, outer_glow))
        return fr, fg, fb, fa

    if outer_glow > 0.01:
        return glow_r, glow_g, glow_b, outer_glow
    return 0.0, 0.0, 0.0, 0.0


POISON_SKULL_PAL = {
    "body_mul": (0.76, 1.00, 0.58), "body_add": (0.12, 0.04, 0.00),
    "dark_mul": (0.92, 0.86, 0.94), "dark_add": (0.05, 0.12, 0.03),
    "pupil": (0.58, 0.95, 0.12), "outline": (0.08, 0.22, 0.05), "glow": (0.46, 1.00, 0.18),
}

SHADOW_SKULL_PAL = {
    "body_mul": (0.86, 0.56, 1.00), "body_add": (0.10, 0.06, 0.08),
    "dark_mul": (0.92, 0.94, 0.86), "dark_add": (0.08, 0.03, 0.16),
    "pupil": (0.94, 0.44, 1.00), "outline": (0.14, 0.04, 0.24), "glow": (0.68, 0.26, 1.00),
}


def sprite_poison_skull_2d(x, y, w, h):
    return _sprite_skull_2d(x, y, w, h, POISON_SKULL_PAL)


def sprite_shadow_skull_2d(x, y, w, h):
    return _sprite_skull_2d(x, y, w, h, SHADOW_SKULL_PAL)


def _dist_seg(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    denom = vx * vx + vy * vy
    t = clamp((wx * vx + wy * vy) / denom) if denom > 1e-9 else 0.0
    return math.hypot(px - (ax + vx * t), py - (ay + vy * t))


def sprite_frost_flake_2d(x, y, w, h):
    """Crisp 6-pointed crystalline 2D snowflake (64x64) with dark ice contrast rim and frost glow."""
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    r = math.hypot(nx, ny)
    ang = math.atan2(ny, nx)

    # Fold into 6-fold radial symmetry: angle within [0, pi/6] from the nearest arm axis
    sector = math.pi / 3.0
    a = abs(((ang + math.pi / 6.0) % sector) - math.pi / 6.0)
    # Local coords where +lx runs along the snowflake arm and ly is perpendicular distance to arm
    lx = r * math.cos(a)
    ly = r * math.sin(a)

    # 1. Main crystal arm (tapered tip at r = 0.78)
    d_arm = _dist_seg(lx, ly, 0.0, 0.0, 0.76, 0.0) - (0.068 - 0.022 * clamp(lx / 0.76))
    # 2. Inner V-branch pair at r = 0.36
    d_b1 = _dist_seg(lx, ly, 0.34, 0.0, 0.54, 0.20) - 0.046
    # 3. Outer V-branch pair at r = 0.56
    d_b2 = _dist_seg(lx, ly, 0.55, 0.0, 0.70, 0.15) - 0.040
    # 4. Crisp hexagonal crystal core plate (flat hex radius ~0.22)
    hex_r = lx * 0.8660254 + ly * 0.5
    d_core = max(hex_r, ly * 1.15) - 0.21
    # Tiny diamond crystal finial at arm tip
    d_tip = math.hypot((lx - 0.76) * 1.1, ly * 1.4) - 0.062

    sdf = min(d_arm, d_b1, d_b2, d_core, d_tip)

    body = 1.0 - smoothstep(-0.025, 0.032, sdf)
    outline = (1.0 - smoothstep(0.0, 0.065, abs(sdf))) * 0.88
    border_fade = 1.0 - smoothstep(0.80, 0.98, max(abs(nx), abs(ny)))
    outer_glow = (1.0 - smoothstep(0.0, 0.28, max(0.0, sdf))) * 0.45 * border_fade

    # Bright glacier-white core fading to crisp cyan-blue along the crystal arms
    core_shine = clamp(1.0 - r * 0.85)
    # Subtle darker hex facet inset ring so the center reads like cut ice
    inner_cut = (1.0 - smoothstep(0.0, 0.035, abs(d_core + 0.075))) * 0.35
    rr = clamp(0.56 + 0.44 * core_shine - inner_cut * 0.28)
    gg = clamp(0.88 + 0.12 * core_shine - inner_cut * 0.12)
    bb = clamp(1.00 - inner_cut * 0.04)

    out_r, out_g, out_b = 0.06, 0.18, 0.36
    glow_r, glow_g, glow_b = 0.38, 0.86, 1.00

    if body > 0.01:
        edge_w = clamp(outline * 0.72)
        fr = rr * (1.0 - edge_w) + out_r * edge_w
        fg = gg * (1.0 - edge_w) + out_g * edge_w
        fb = bb * (1.0 - edge_w) + out_b * edge_w
        fa = clamp(max(body, outer_glow))
        return fr, fg, fb, fa

    if outer_glow > 0.01:
        return glow_r, glow_g, glow_b, outer_glow
    return 0.0, 0.0, 0.0, 0.0


def sprite_fire_flame_2d(x, y, w, h):
    """Crisp stylized 2D flame icon (64x64) with white-gold core, side flame licks, dark outline and warm glow."""
    raw_nx = (x + 0.5) / w * 2.0 - 1.0
    raw_ny = (y + 0.5) / h * 2.0 - 1.0
    # Shift slightly down so tip and bottom glow have generous margin inside 64x64
    nx = raw_nx
    ny = raw_ny - 0.04

    # Vertical parameter t: 0 at rounded flame base (ny = +0.68), 1 at pointed tip (ny = -0.78)
    t = clamp((0.68 - ny) / 1.46)
    # Gentle S-curve sway of main flame spine
    spine_x = 0.08 * math.sin(t * math.pi * 1.45) - 0.04 * (t ** 1.6)
    # Tear-drop width envelope: round full belly near t=0.25, sharp tapered tip at t=1
    half_w = 0.54 * (math.sin(t * math.pi) ** 0.72) * (1.0 - 0.42 * (t ** 1.5))
    if ny > 0.68 or ny < -0.78:
        d_main = math.hypot(nx - spine_x, ny - clamp(ny, -0.78, 0.68)) + 0.02
    else:
        d_main = abs(nx - spine_x) - half_w

    # Left flickering flame lick
    lt = clamp((0.52 - ny) / 0.88)
    lx_spine = -0.28 - 0.14 * (lt ** 1.1)
    lw = 0.24 * (math.sin(lt * math.pi) ** 0.75) * (1.0 - 0.35 * lt)
    d_left = (math.hypot(nx - lx_spine, ny - clamp(ny, -0.36, 0.52)) + 0.02) if (ny > 0.52 or ny < -0.36) else (abs(nx - lx_spine) - lw)

    # Right smaller flame lick
    rt = clamp((0.56 - ny) / 0.96)
    rx_spine = 0.26 + 0.13 * (rt ** 1.15)
    rw = 0.23 * (math.sin(rt * math.pi) ** 0.75) * (1.0 - 0.35 * rt)
    d_right = (math.hypot(nx - rx_spine, ny - clamp(ny, -0.40, 0.56)) + 0.02) if (ny > 0.56 or ny < -0.40) else (abs(nx - rx_spine) - rw)

    # Smooth union (min) of main tongue + side licks + rounded ember base
    d_base = math.hypot(nx / 0.46, (ny - 0.34) / 0.34) - 1.0
    sdf = min(d_main, d_left, d_right, d_base * 0.36)

    body = 1.0 - smoothstep(-0.035, 0.04, sdf)
    outline = (1.0 - smoothstep(0.0, 0.075, abs(sdf))) * 0.85
    border_fade = 1.0 - smoothstep(0.80, 0.98, max(abs(raw_nx), abs(raw_ny)))
    outer_glow = (1.0 - smoothstep(0.0, 0.30, max(0.0, sdf))) * 0.45 * border_fade

    # Molten white-yellow inner flame teardrop nestled inside the base
    ct = clamp((0.56 - ny) / 0.90)
    cx = 0.04 * math.sin(ct * math.pi * 1.2)
    cw = 0.26 * (math.sin(ct * math.pi) ** 0.78) * (1.0 - 0.3 * ct)
    d_core = 1.0 if (ny > 0.56 or ny < -0.34) else (abs(nx - cx) - cw)
    core = 1.0 - smoothstep(-0.06, 0.10, d_core)

    # Outer fiery crimson-orange -> warm gold mid -> bright white-gold inner core
    heat = clamp(1.0 - t * 0.65)
    rr = clamp(0.96 + 0.04 * heat)
    gg = clamp(0.24 + 0.48 * heat + 0.26 * core)
    bb = clamp(0.04 + 0.12 * heat + 0.62 * core)

    out_r, out_g, out_b = 0.26, 0.04, 0.02
    glow_r, glow_g, glow_b = 1.00, 0.44, 0.06

    if body > 0.01:
        edge_w = clamp(outline * 0.72)
        fr = rr * (1.0 - edge_w) + out_r * edge_w
        fg = gg * (1.0 - edge_w) + out_g * edge_w
        fb = bb * (1.0 - edge_w) + out_b * edge_w
        fa = clamp(max(body, outer_glow))
        return fr, fg, fb, fa

    if outer_glow > 0.01:
        return glow_r, glow_g, glow_b, outer_glow
    return 0.0, 0.0, 0.0, 0.0


def sprite_blood_drop_2d(x, y, w, h):
    """Crisp stylized 2D blood drop icon (64x64): round belly, pointed tip, gloss spot, dark outline and red glow."""
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    cy, r, tip = 0.26, 0.46, -0.76
    # The circle of the belly joined to the tip by its two tangents
    dist = cy - tip
    sin_a = r / dist
    cos_a = math.sqrt(1.0 - sin_a * sin_a)
    ax = abs(nx)
    along = (ny - tip) * cos_a + ax * sin_a
    side = ax * cos_a - (ny - tip) * sin_a
    circle = math.hypot(nx, ny - cy) - r
    if along < 0.0:
        sdf = math.hypot(nx, ny - tip)
    elif along < dist * cos_a:
        sdf = side
    else:
        sdf = circle
    body = 1.0 - smoothstep(-0.035, 0.04, sdf)
    edge = (1.0 - smoothstep(0.0, 0.085, abs(sdf))) * 0.75
    border_fade = 1.0 - smoothstep(0.80, 0.98, max(ax, abs(ny)))
    glow = (1.0 - smoothstep(0.0, 0.30, max(0.0, sdf))) * 0.50 * border_fade
    if body > 0.01:
        light = clamp(0.5 - (ny - cy) * 0.55 - nx * 0.25)
        gloss = 1.0 - smoothstep(0.55, 1.0, math.hypot((nx + 0.17) / 0.13, (ny - 0.14) / 0.22))
        rim = (1.0 - smoothstep(0.0, 0.16, abs(math.hypot(nx, ny - cy) - 0.33))) * clamp((ny - cy) * 2.2) * 0.35
        rr = clamp(0.70 + 0.30 * light + 0.3 * gloss)
        gg = clamp(0.03 + 0.10 * light + 0.78 * gloss + 0.30 * rim)
        bb = clamp(0.05 + 0.08 * light + 0.74 * gloss + 0.24 * rim)
        return (rr * (1.0 - edge) + 0.20 * edge, gg * (1.0 - edge), bb * (1.0 - edge) + 0.02 * edge,
                clamp(max(body, glow)))
    if glow > 0.01:
        return 1.0, 0.10, 0.10, glow
    return 0.0, 0.0, 0.0, 0.0


def sprite_heal_plus_2d(x, y, w, h):
    """Crisp stylized 2D green healing cross (64x64): rounded arms, light from above, dark outline and green glow."""
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    ax, ay = abs(nx), abs(ny)

    def rounded(px, py, hx, hy, rad):
        qx, qy = px - hx + rad, py - hy + rad
        return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - rad

    sdf = min(rounded(ax, ay, 0.68, 0.25, 0.09), rounded(ax, ay, 0.25, 0.68, 0.09))
    body = 1.0 - smoothstep(-0.035, 0.04, sdf)
    edge = (1.0 - smoothstep(0.0, 0.085, abs(sdf))) * 0.75
    border_fade = 1.0 - smoothstep(0.80, 0.98, max(ax, ay))
    glow = (1.0 - smoothstep(0.0, 0.30, max(0.0, sdf))) * 0.50 * border_fade
    if body > 0.01:
        light = clamp(0.5 - ny * 0.6)
        core = 1.0 - smoothstep(0.0, 0.42, math.hypot(nx, ny))
        rr = clamp(0.18 + 0.42 * light + 0.30 * core)
        gg = clamp(0.80 + 0.20 * light)
        bb = clamp(0.20 + 0.30 * light + 0.30 * core)
        return (rr * (1.0 - edge) + 0.02 * edge, gg * (1.0 - edge) + 0.22 * edge, bb * (1.0 - edge) + 0.05 * edge,
                clamp(max(body, glow)))
    if glow > 0.01:
        return 0.24, 1.0, 0.34, glow
    return 0.0, 0.0, 0.0, 0.0


def sprite_shield_2d(x, y, w, h):
    """Crisp stylized 2D shield icon (64x64): bright rim, two-tone blue face, dark outline and pale blue glow."""
    nx = (x + 0.5) / w * 2.0 - 1.0
    ny = (y + 0.5) / h * 2.0 - 1.0
    ax = abs(nx)
    half, shoulder, tip = 0.58, -0.05, 0.74
    t = clamp((ny - shoulder) / (tip - shoulder))
    slope = half * 1.9 * t ** 0.9 / (tip - shoulder)
    side = (ax - half * (1.0 - t ** 1.9)) / math.sqrt(1.0 + slope * slope)
    # The top edge peaks in the middle and at the corners
    top = (-0.72 + 0.11 * math.sin(math.pi * min(1.0, ax / half))) - ny
    sdf = math.hypot(nx, ny - tip) if ny > tip else max(side, top)
    if side > 0.0 and top > 0.0:
        sdf = math.hypot(side, top)
    body = 1.0 - smoothstep(-0.035, 0.04, sdf)
    edge = (1.0 - smoothstep(0.0, 0.085, abs(sdf))) * 0.75
    border_fade = 1.0 - smoothstep(0.80, 0.98, max(ax, abs(ny)))
    glow = (1.0 - smoothstep(0.0, 0.28, max(0.0, sdf))) * 0.50 * border_fade
    if body > 0.01:
        light = clamp(0.55 - ny * 0.45)
        rim = smoothstep(-0.21, -0.17, sdf)
        groove = (1.0 - smoothstep(0.0, 0.05, abs(sdf + 0.20))) * 0.45
        left = 1.0 - smoothstep(-0.03, 0.03, nx)
        face = (0.12 + 0.16 * light + 0.14 * left, 0.42 + 0.26 * light + 0.18 * left, 0.86 + 0.14 * light)
        metal = (0.72 + 0.28 * light, 0.84 + 0.16 * light, 0.96 + 0.04 * light)
        out = []
        for f, m, dark in zip(face, metal, (0.02, 0.07, 0.22)):
            c = clamp((f * (1.0 - rim) + m * rim) * (1.0 - groove))
            out.append(c * (1.0 - edge) + dark * edge)
        return out[0], out[1], out[2], clamp(max(body, glow))
    if glow > 0.01:
        return 0.42, 0.78, 1.0, glow
    return 0.0, 0.0, 0.0, 0.0


SPRITES = [
    ("Spark.tga", 32, 32, sprite_spark),
    ("Mote.tga", 32, 32, sprite_mote),
    ("Plus.tga", 32, 32, sprite_plus),
    ("Leaf.tga", 32, 32, sprite_leaf),
    ("Star.tga", 32, 32, sprite_star),
    ("Shard.tga", 32, 32, sprite_shard),
    ("Bubble.tga", 64, 64, sprite_bubble),
    ("Rim.tga", 32, 64, sprite_rim),
    ("Glow.tga", 64, 64, sprite_glow),
    ("PoisonSkull2D.tga", 64, 64, sprite_poison_skull_2d),
    ("ShadowSkull2D.tga", 64, 64, sprite_shadow_skull_2d),
    ("FrostFlake2D.tga", 64, 64, sprite_frost_flake_2d),
    ("FireFlame2D.tga", 64, 64, sprite_fire_flame_2d),
    ("BloodDrop2D.tga", 64, 64, sprite_blood_drop_2d),
    ("HealPlus2D.tga", 64, 64, sprite_heal_plus_2d),
    ("Shield2D.tga", 64, 64, sprite_shield_2d),
]

if __name__ == "__main__":
    for name, w, h, fn in FILLS:
        save_tga(FILL_OUT, name, w, h, fn)
    for name, w, h, fn in SPRITES:
        save_tga(FX_OUT, name, w, h, fn)
    print("wrote %d school fill textures to %s and %d FX sprites to %s" % (
        len(FILLS), os.path.normpath(FILL_OUT), len(SPRITES), os.path.normpath(FX_OUT)))
