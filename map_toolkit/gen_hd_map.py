#!/usr/bin/env python3
"""
gen_hd_map.py -- 2x Higher-Resolution Map Geometry (128x192 @ 8px) &
                 Rich Seamless 32x32 RGB444 Tile Textures (Zero graph-paper grid)

Outputs directly into final.srcs/sources_1/new/assets/:
  - map_tiles.mem  (32,768 lines = 128 x 256, 4-bit hex tile IDs 0..11)
  - tile_rom.mem   (16,384 lines = 16 x 32 x 32, 12-bit RGB444 hex)
  - map_params.svh (updated constants synced to 128x192 @ 8px)
"""
import math
import os
import random

W, H, T = 128, 192, 8       # 128*8 = 1024 px, 192*8 = 1536 px (same world size!)
H_ALLOC = 256               # 2**8 rows for hardware {row[7:0], col[6:0]}
TEX_SZ = 32                 # 32x32 seamless RGB444 textures (4x pixels per tile pattern!)

# Tile IDs (0..7 keep exact original physics semantics; 8..12 are visual accents)
(VOID, LANE_L, LANE_R, MID, BASE, SPRING, STONE, BUSH,
 LANE_CURB, STONE_WALL, BASE_INLAY, SPRING_RIM, BOSS_PIT) = range(13)

ASSETS_DIR = os.path.join(
    os.path.dirname(os.path.abspath(__file__)),
    "..", "final.srcs", "sources_1", "new", "assets"
)

def q444(r, g, b):
    rq = max(0, min(15, int(round(r / 17.0))))
    gq = max(0, min(15, int(round(g / 17.0))))
    bq = max(0, min(15, int(round(b / 17.0))))
    return (rq << 8) | (gq << 4) | bq

def clamp_rgb(r, g, b):
    return (max(0, min(255, int(r))), max(0, min(255, int(g))), max(0, min(255, int(b))))

def lane_r_xc_16(y16):
    yy16 = min(y16, 96.0 - y16)
    t = max(0.0, min(1.0, (yy16 - 10.0) / (47.5 - 10.0)))
    return 44.0 + 5.0 * math.sin(math.pi / 2.0 * t)

def build_grid():
    g = [[VOID] * W for _ in range(H)]
    def inside(x, y):
        return 0 <= x < W and 0 <= y < H

    for y in range(H):
        yy = min(y, H - 1 - y)
        y16 = (y + 0.5) / 2.0
        yy16 = (yy + 0.5) / 2.0
        xc = lane_r_xc_16(y16)
        for x in range(W):
            x16 = (x + 0.5) / 2.0
            # Left lane (straight)
            if 6.0 <= x16 <= 14.0 and yy16 >= 6.0:
                g[y][x] = LANE_L
            # Right curved lane (peaks at xc=49.0 = 784 px, x in [724, 844] px)
            if yy16 >= 8.0 and (xc - 3.75) <= x16 < (xc + 3.75):
                g[y][x] = LANE_R
            # Mid hourglass corridor (smooth 2x diagonals connecting left & right lanes)
            hm = 4.0 + 4.0 * abs(x16 - 32.0) / 18.0
            if 14.0 <= x16 <= 46.0 and abs(y16 - 48.0) <= hm:
                g[y][x] = MID
            # Base oval (smooth 2x ellipse!)
            if ((x16 - 32.0) / 27.0) ** 2 + ((yy16 - 6.5) / 6.5) ** 2 <= 1.0:
                g[y][x] = BASE
            # Healing spring oval (smooth 2x ellipse!)
            if ((x16 - 32.0) / 15.0) ** 2 + ((yy16 - 6.5) / 3.5) ** 2 <= 1.0:
                g[y][x] = SPRING
            # Outward-extending circular Caesar Pool (BOSS_PIT) branching east of right lane
            # Gateway neck (88 px wide mouth with clear upper/lower stone jaws)
            if 52.0 <= x16 <= 55.5 and abs(y16 - 48.0) <= 2.75:
                g[y][x] = BOSS_PIT
            # Circular sanctum arena: center (57.5, 48.0) = (920, 768) px, radius 4.9 = 78.4 px (dia ~157 px)
            if (x16 - 57.5) ** 2 + (y16 - 48.0) ** 2 <= 4.9 ** 2:
                g[y][x] = BOSS_PIT

    # Stone walls: keep original 16px-thick barrier (2 layers of 8px cells):
    #   inner layer facing walkable floor -> STONE (6)
    #   deeper outer layer -> STONE_WALL (9)
    # Wraps BOTH the interior island AND the full exterior perimeter of the Caesar Pool!
    base = [row[:] for row in g]
    stone_outer = [[False] * W for _ in range(H)]
    for y in range(H):
        yy = min(y, H - 1 - y)
        y16 = (y + 0.5) / 2.0
        yy16 = (yy + 0.5) / 2.0
        x0_16 = lane_r_xc_16(y16) - 3.75
        for x in range(W):
            x16 = (x + 0.5) / 2.0
            in_island = (yy16 >= 7.0 and 14.0 <= x16 < x0_16)
            in_pool_rim = (x16 >= 52.0 and abs(y16 - 48.0) <= 9.5)
            if base[y][x] != VOID or not (in_island or in_pool_rim):
                continue
            # Distance 1 from walkable (8-nbr) -> STONE front wall
            near1 = any(
                inside(x + dx, y + dy) and base[y + dy][x + dx] != VOID
                for dx in (-1, 0, 1) for dy in (-1, 0, 1)
            )
            if near1:
                g[y][x] = STONE
                stone_outer[y][x] = True

    for y in range(H):
        yy = min(y, H - 1 - y)
        y16 = (y + 0.5) / 2.0
        yy16 = (yy + 0.5) / 2.0
        x0_16 = lane_r_xc_16(y16) - 3.75
        for x in range(W):
            x16 = (x + 0.5) / 2.0
            in_island = (yy16 >= 7.0 and 14.0 <= x16 < x0_16)
            in_pool_rim = (x16 >= 52.0 and abs(y16 - 48.0) <= 9.5)
            if g[y][x] != VOID or not (in_island or in_pool_rim):
                continue
            near_stone = any(
                inside(x + dx, y + dy) and stone_outer[y + dy][x + dx]
                for dx in (-1, 0, 1) for dy in (-1, 0, 1)
            )
            if near_stone:
                g[y][x] = STONE_WALL

    # Mid corridor two symmetric stone arcs (2x2 blocks preserving exact solid barriers)
    left_arcs = [(20, 44), (21, 45), (21, 46), (22, 47), (22, 48), (21, 49), (21, 50), (20, 51)]
    for bx, by in left_arcs:
        for dy in (0, 1):
            for dx in (0, 1):
                g[by * 2 + dy][bx * 2 + dx] = STONE
                g[by * 2 + dy][(63 - bx) * 2 + dx] = STONE

    # 7 exact bushes expanded identically so calc_bush_id (col=x>>4, row=y>>4) stays 100% intact
    def fill_16(x0, x1, y0, y1, tid):
        for y in range(y0 * 2, (y1 + 1) * 2):
            for x in range(x0 * 2, (x1 + 1) * 2):
                if g[y][x] not in (VOID, STONE, STONE_WALL):
                    g[y][x] = tid

    fill_16(6, 7, 41, 44, BUSH);  fill_16(6, 7, 51, 54, BUSH)    # Left lane x2 (IDs 1, 2)
    fill_16(50, 51, 39, 42, BUSH); fill_16(50, 51, 53, 56, BUSH) # Right lane flanking Caesar Pool (IDs 6, 7)
    fill_16(31, 32, 45, 50, BUSH)                                # Mid center (ID 4)
    fill_16(26, 27, 46, 49, BUSH); fill_16(36, 37, 46, 49, BUSH) # Mid left/right (IDs 3, 5)

    # Visual accent pass (keeps physics strictly identical to parent tile!)
    snap = [row[:] for row in g]
    for y in range(H):
        yy = min(y, H - 1 - y)
        y16 = (y + 0.5) / 2.0
        yy16 = (yy + 0.5) / 2.0
        for x in range(W):
            x16 = (x + 0.5) / 2.0
            cur = snap[y][x]
            if cur in (LANE_L, LANE_R, MID):
                # Subtle curbstone edging where lane meets VOID / STONE / STONE_WALL
                if any(
                    (not inside(x + dx, y + dy)) or snap[y + dy][x + dx] in (VOID, STONE, STONE_WALL)
                    for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1))
                ):
                    g[y][x] = LANE_CURB
            elif cur == SPRING:
                # Shimmering shallow water rim touching BASE
                if any(
                    inside(x + dx, y + dy) and snap[y + dy][x + dx] == BASE
                    for dx, dy in ((-1, 0), (1, 0), (0, -1), (0, 1))
                ):
                    g[y][x] = SPRING_RIM
            elif cur == BASE:
                r_ell = math.sqrt(((x16 - 32.0) / 27.0) ** 2 + ((yy16 - 6.5) / 6.5) ** 2)
                if 0.74 <= r_ell <= 0.85 or (abs(x16 - 32.0) <= 1.0 and yy16 >= 10.0):
                    g[y][x] = BASE_INLAY

    return g

def paint_textures():
    """Generate 16 seamless 32x32 RGB444 textures (zero graph-paper grid!)."""
    rom = [0] * (16 * TEX_SZ * TEX_SZ)
    rng = random.Random(20261226)

    def set_px(tid, x, y, rgb):
        rom[(tid << 10) | ((y & 31) << 5) | (x & 31)] = q444(*rgb)

    # Tiny smooth noise helper periodic mod 32
    def make_noise(seed, amp=8):
        r = random.Random(seed)
        grid = [[r.uniform(-1.0, 1.0) for _ in range(8)] for _ in range(8)]
        out = [[0.0] * 32 for _ in range(32)]
        for y in range(32):
            gy = y / 4.0
            iy = int(gy) % 8
            iy1 = (iy + 1) % 8
            fy = gy - int(gy)
            for x in range(32):
                gx = x / 4.0
                ix = int(gx) % 8
                ix1 = (ix + 1) % 8
                fx = gx - int(gx)
                v0 = grid[iy][ix] * (1 - fx) + grid[iy][ix1] * fx
                v1 = grid[iy1][ix] * (1 - fx) + grid[iy1][ix1] * fx
                out[y][x] = (v0 * (1 - fy) + v1 * fy) * amp
        return out

    # 0: VOID — deep obsidian slate chasm with carved diagonal relief
    n0 = make_noise(10, 7)
    for y in range(32):
        for x in range(32):
            diag = (x + y) % 16
            seam = -8 if diag == 0 else (4 if diag == 1 else 0)
            cross = -4 if (x - y) % 32 == 0 else 0
            fine = rng.randint(-3, 3)
            v = n0[y][x] + seam + cross + fine
            set_px(VOID, x, y, clamp_rgb(24 + v * 0.7, 32 + v * 0.8, 48 + v))

    # 1: LANE_L — cool silver-blue sandstone flagstones (organic staggered masonry)
    n1 = make_noise(21, 9)
    for y in range(32):
        row = y // 8
        off = 8 if (row % 2 == 1) else 0
        ly = y % 8
        for x in range(32):
            lx = (x + off) % 16
            brick_id = (row * 3 + ((x + off) // 16) * 5) % 4
            tint = (-6, 0, 5, 2)[brick_id]
            base = (182 + tint + n1[y][x], 210 + tint + n1[y][x], 238 + tint + n1[y][x] * 0.7)
            if ly == 0 or lx == 0:
                base = (base[0] - 28, base[1] - 26, base[2] - 22)
            elif ly == 1 or lx == 1:
                base = (base[0] + 10, base[1] + 10, base[2] + 8)
            elif ly == 7:
                base = (base[0] - 10, base[1] - 10, base[2] - 8)
            if rng.random() < 0.04:
                base = (base[0] - 14, base[1] - 14, base[2] - 12)
            set_px(LANE_L, x, y, clamp_rgb(*base))

    # 2: LANE_R — warm sage-jade mossy flagstones (Caesar lane)
    n2 = make_noise(32, 10)
    for y in range(32):
        row = y // 8
        off = 6 if (row % 2 == 1) else 0
        ly = y % 8
        for x in range(32):
            lx = (x + off) % 16
            brick_id = (row * 7 + ((x + off) // 16) * 3) % 4
            tint = (-6, 2, 6, -2)[brick_id]
            base = (176 + tint + n2[y][x], 222 + tint + n2[y][x], 208 + tint + n2[y][x] * 0.8)
            if ly == 0 or lx == 0:
                # subtle mossy mortar seam
                moss = rng.random() < 0.35
                base = (98, 152, 120) if moss else (base[0] - 32, base[1] - 24, base[2] - 28)
            elif ly == 1 or lx == 1:
                base = (base[0] + 9, base[1] + 10, base[2] + 8)
            elif rng.random() < 0.05:
                base = (128, 186, 152)
            set_px(LANE_R, x, y, clamp_rgb(*base))

    # 3: MID — polished pale-azure marble plaza (diamond & beveled slab motif)
    n3 = make_noise(43, 8)
    for y in range(32):
        for x in range(32):
            vein = math.sin((x * 0.25 + y * 0.19) * math.pi / 2.0) * 5.0
            cx, cy = (x % 16) - 8, (y % 16) - 8
            diam = abs(cx) + abs(cy)
            base = (196 + n3[y][x] + vein, 224 + n3[y][x] + vein, 238 + n3[y][x] * 0.7)
            if x % 16 == 0 or y % 16 == 0:
                base = (base[0] - 22, base[1] - 20, base[2] - 18)
            elif diam == 7:
                base = (base[0] - 12, base[1] - 8, base[2] - 4)
            elif diam < 4:
                base = (base[0] + 10, base[1] + 10, base[2] + 8)
            set_px(MID, x, y, clamp_rgb(*base))

    # 4: BASE — warm ivory-sandstone courtyard paving slabs
    n4 = make_noise(54, 8)
    for y in range(32):
        row = y // 16
        off = 8 if row % 2 else 0
        ly = y % 16
        for x in range(32):
            lx = (x + off) % 16
            base = (224 + n4[y][x], 212 + n4[y][x], 184 + n4[y][x] * 0.8)
            if ly == 0 or lx == 0:
                base = (base[0] - 34, base[1] - 34, base[2] - 30)
            elif ly == 1 or lx == 1:
                base = (base[0] + 12, base[1] + 11, base[2] + 9)
            elif ly == 15 or lx == 15:
                base = (base[0] - 14, base[1] - 14, base[2] - 12)
            elif (lx == 8 and ly == 8):
                base = (base[0] - 10, base[1] - 10, base[2] - 8)
            set_px(BASE, x, y, clamp_rgb(*base))

    # 5: SPRING — luminous turquoise healing water with organic caustic ripples
    for y in range(32):
        for x in range(32):
            w1 = math.sin(2 * math.pi * (x / 16.0 + math.sin(2 * math.pi * y / 32.0) * 0.25))
            w2 = math.cos(2 * math.pi * (y / 16.0 - math.cos(2 * math.pi * x / 32.0) * 0.25))
            c = (w1 + w2) * 0.5
            if c > 0.55:
                rgb = (210, 248, 255)
            elif c > 0.2:
                rgb = (132, 224, 244)
            elif c > -0.35:
                rgb = (92, 196, 226)
            else:
                rgb = (68, 168, 206)
            set_px(SPRING, x, y, rgb)

    # 6: STONE — 3D beveled carved castle stone rampart
    n6 = make_noise(65, 11)
    for y in range(32):
        row = y // 8
        off = 8 if row % 2 else 0
        ly = y % 8
        for x in range(32):
            lx = (x + off) % 16
            tint = (-8, 0, 7, -3)[(row * 5 + ((x + off) // 16) * 3) % 4]
            base = (112 + tint + n6[y][x], 124 + tint + n6[y][x], 142 + tint + n6[y][x])
            if ly == 0 or lx == 0:
                base = (48, 56, 68)
            elif ly == 1 or lx == 1:
                base = (base[0] + 34, base[1] + 36, base[2] + 38)
            elif ly == 7 or lx == 15:
                base = (base[0] - 26, base[1] - 26, base[2] - 24)
            set_px(STONE, x, y, clamp_rgb(*base))

    # 7: BUSH — lush multi-layered emerald foliage canopy
    centers = [
        (5, 6, 6), (16, 4, 7), (26, 7, 6),
        (10, 15, 7), (22, 16, 7), (3, 21, 6),
        (14, 26, 7), (26, 25, 6), (31, 14, 5), (0, 14, 5),
    ]
    for y in range(32):
        for x in range(32):
            best_d = 99.0
            best_dy = 0.0
            for cx, cy, cr in centers:
                dx = ((x - cx + 16) % 32) - 16
                dy = ((y - cy + 16) % 32) - 16
                d = math.sqrt(dx * dx + dy * dy) / cr
                if d < best_d:
                    best_d = d
                    best_dy = (dy - dx * 0.25) / cr
            if best_d > 0.92:
                rgb = (22, 72, 38)       # deep canopy shadow
            elif best_dy < -0.25 and best_d < 0.72:
                rgb = (108, 214, 122)    # sunlit leaf tip
            elif best_dy < 0.15:
                rgb = (60, 168, 86)      # rich mid emerald
            else:
                rgb = (36, 118, 58)      # shaded underside leaf
            if rng.random() < 0.06:
                rgb = (rgb[0] + 18, rgb[1] + 22, rgb[2] + 14)
            set_px(BUSH, x, y, clamp_rgb(*rgb))

    # 8: LANE_CURB — carved cool border trim stone flanking lanes
    for y in range(32):
        for x in range(32):
            v = ((x % 8) == 0 or (y % 8) == 0)
            b = (146 + n1[y][x] * 0.5, 164 + n1[y][x] * 0.5, 186 + n1[y][x] * 0.5)
            if v:
                b = (b[0] - 28, b[1] - 28, b[2] - 26)
            elif (x % 8 == 1 or y % 8 == 1):
                b = (b[0] + 18, b[1] + 18, b[2] + 18)
            set_px(LANE_CURB, x, y, clamp_rgb(*b))

    # 9: STONE_WALL — deeper shadowed cliff rock behind outer rampart
    for y in range(32):
        row = y // 8
        off = 4 if row % 2 else 0
        ly = y % 8
        for x in range(32):
            lx = (x + off) % 16
            base = (68 + n6[y][x], 78 + n6[y][x], 96 + n6[y][x])
            if ly == 0 or lx == 0:
                base = (34, 40, 52)
            elif ly == 1:
                base = (base[0] + 18, base[1] + 20, base[2] + 24)
            elif ly == 7:
                base = (base[0] - 18, base[1] - 18, base[2] - 18)
            set_px(STONE_WALL, x, y, clamp_rgb(*base))

    # 10: BASE_INLAY — ornate warm gold-trimmed courtyard stone
    for y in range(32):
        for x in range(32):
            bx, by = x % 16, y % 16
            if bx in (0, 15) or by in (0, 15):
                rgb = (182, 148, 86)     # antique gold trim
            elif bx in (2, 13) or by in (2, 13):
                rgb = (238, 224, 178)    # bright bevel
            elif (bx + by) % 8 == 0:
                rgb = (212, 194, 152)
            else:
                rgb = (224 + n4[y][x] * 0.5, 206 + n4[y][x] * 0.5, 166 + n4[y][x] * 0.5)
            set_px(BASE_INLAY, x, y, clamp_rgb(*rgb))

    # 11: SPRING_RIM — shimmering aqua foam edge around healing pool
    for y in range(32):
        for x in range(32):
            foam = math.sin(2 * math.pi * x / 8.0) + math.cos(2 * math.pi * y / 8.0)
            if foam > 0.7:
                rgb = (238, 252, 255)
            elif foam > -0.2:
                rgb = (170, 238, 248)
            else:
                rgb = (118, 214, 238)
            set_px(SPRING_RIM, x, y, rgb)

    # 12: BOSS_PIT — dark amethyst-charcoal sanctum stone with subtle purple rune seams
    n12 = make_noise(129, 9)
    for y in range(32):
        row = y // 8
        off = 8 if (row % 2 == 1) else 0
        ly = y % 8
        for x in range(32):
            lx = (x + off) % 16
            brick_id = (row * 5 + ((x + off) // 16) * 7) % 4
            tint = (-5, 0, 5, -2)[brick_id]
            base = (76 + tint + n12[y][x] * 0.8, 62 + tint + n12[y][x] * 0.7, 102 + tint + n12[y][x])
            if ly == 0 or lx == 0:
                base = (42, 34, 60)
            elif ly == 1 or lx == 1:
                base = (base[0] + 10, base[1] + 8, base[2] + 16)
            elif (x % 16 == 8 and y % 16 in (6, 7, 8, 9)) or (y % 16 == 8 and x % 16 in (6, 7, 8, 9)):
                base = (138, 96, 192)  # subtle glowing rune cross motif
            elif ((x + y) % 16 == 0 and (x % 8 == 4)):
                base = (122, 82, 174)
            set_px(BOSS_PIT, x, y, clamp_rgb(*base))

    # Reserved 13..15: dark slate
    for tid in range(13, 16):
        for y in range(32):
            for x in range(32):
                set_px(tid, x, y, (34, 34, 51))

    return rom

def verify_anchors(g):
    blocked_ids = {VOID, STONE, STONE_WALL}
    checks = [
        ("HERO_1P_SPAWN", 512, 1368), ("HERO_2P_SPAWN", 512, 168),
        ("NEXUS_1P", 512, 1432), ("NEXUS_2P", 512, 104),
        ("TOWER_0", 160, 984), ("TOWER_1", 776, 984),
        ("TOWER_2", 160, 552), ("TOWER_3", 776, 552),
        ("BOSS", 920, 768), ("VANG_1P", 728, 1352), ("VANG_2P", 728, 184),
        ("MEDPACK_0", 128, 768), ("MEDPACK_1", 512, 768),
    ]
    # Lane waypoints from lane_unit_ctrl.sv & boss_vanguard_ctrl.sv
    for y in (1160, 984, 768, 552, 328, 200, 104, 1352, 1432):
        checks.append((f"WP_L_{y}", 160, y))
    for (x, y) in [(728,1288),(752,1160),(776,984),(784,768),(776,552),(752,360),(728,104),
                   (728,264),(752,360),(776,552),(784,768),(776,984),(752,1160),(728,1432)]:
        checks.append((f"WP_R_{x}_{y}", x, y))

    bad = []
    for name, px, py in checks:
        col, row = px // T, py // T
        tid = g[row][col]
        if tid in blocked_ids:
            bad.append((name, px, py, col, row, tid))
    if bad:
        raise RuntimeError(f"BLOCKED anchors detected: {bad}")

    # Verify Caesar Pool 40px interior is all walkable BOSS_PIT & back wall is solid stone
    for name, px, py in [("PIT_W", 880, 768), ("PIT_E", 960, 768), ("PIT_N", 920, 728), ("PIT_S", 920, 808), ("PIT_C", 920, 768)]:
        tid = g[py // T][px // T]
        if tid != BOSS_PIT:
            raise RuntimeError(f"Caesar pool interior {name} ({px},{py}) expected BOSS_PIT({BOSS_PIT}), got {tid}")
    back_tid = g[768 // T][1008 // T]
    if back_tid not in (STONE, STONE_WALL):
        raise RuntimeError(f"Caesar pool back wall (1008,768) expected STONE/STONE_WALL, got {back_tid}")
    print(f"[OK] All {len(checks)} anchors & lane waypoints + Caesar Pool interior/wall verified!")

    # Verify bush count & IDs
    bushes = set()
    for y in range(H):
        for x in range(W):
            if g[y][x] == BUSH:
                c16, r16 = (x * T) >> 4, (y * T) >> 4
                if c16 < 16: bid = 1 if r16 < 48 else 2
                elif c16 < 29: bid = 3
                elif c16 <= 35: bid = 4
                elif c16 < 48: bid = 5
                else: bid = 6 if r16 < 48 else 7
                bushes.add(bid)
    print(f"[OK] Distinct bush IDs present: {sorted(bushes)}")

def write_outputs(g, rom):
    os.makedirs(ASSETS_DIR, exist_ok=True)
    # map_tiles.mem (32,768 lines)
    mem = []
    for r in g:
        mem.extend(r)
    mem.extend([VOID] * (H_ALLOC * W - len(mem)))
    map_path = os.path.join(ASSETS_DIR, "map_tiles.mem")
    with open(map_path, "w", encoding="utf-8") as f:
        f.write("\n".join(f"{v:X}" for v in mem) + "\n")

    # tile_rom.mem (16,384 lines)
    tile_path = os.path.join(ASSETS_DIR, "tile_rom.mem")
    with open(tile_path, "w", encoding="utf-8") as f:
        f.write("\n".join(f"{v:03X}" for v in rom) + "\n")

    # map_params.svh
    svh_path = os.path.join(ASSETS_DIR, "map_params.svh")
    svh = """// ===== Auto-generated by map_toolkit/gen_hd_map.py (2x HD 128x192 @ 8px) =====
localparam MAP_W_TILES = 128;
localparam MAP_H_TILES = 192;
localparam MAP_W_LOG2  = 7;
localparam MAP_H_LOG2  = 8;
localparam TILE_PX_LOG2 = 3;
localparam TEX_PX_LOG2  = 5;
localparam MAP_W_PX    = 1024;
localparam MAP_H_PX    = 1536;
localparam CAM_X_MAX   = 384;
localparam CAM_Y_MAX   = 1056;

localparam [3:0] T_VOID       = 4'd0;
localparam [3:0] T_LANE_L     = 4'd1;
localparam [3:0] T_LANE_R     = 4'd2;
localparam [3:0] T_MID        = 4'd3;
localparam [3:0] T_BASE       = 4'd4;
localparam [3:0] T_SPRING     = 4'd5;
localparam [3:0] T_STONE      = 4'd6;
localparam [3:0] T_BUSH       = 4'd7;
localparam [3:0] T_LANE_CURB  = 4'd8;
localparam [3:0] T_STONE_WALL = 4'd9;
localparam [3:0] T_BASE_INLAY = 4'd10;
localparam [3:0] T_SPRING_RIM = 4'd11;
localparam [3:0] T_BOSS_PIT   = 4'd12;

localparam [15:0] TILE_BLOCKED      = 16'b0000_0010_0100_0001; // 0, 6, 9
localparam [15:0] TILE_BULLET_BLOCK = 16'b0000_0010_0100_0001; // 0, 6, 9
localparam [15:0] TILE_BUSH_MASK    = 16'b0000_0000_1000_0000; // 7
localparam [15:0] TILE_HEAL_MASK    = 16'b0000_1000_0010_0000; // 5, 11
"""
    with open(svh_path, "w", encoding="utf-8") as f:
        f.write(svh)

    print(f"[OK] Wrote {map_path} ({len(mem)} entries)")
    print(f"[OK] Wrote {tile_path} ({len(rom)} entries)")
    print(f"[OK] Wrote {svh_path}")

if __name__ == "__main__":
    grid = build_grid()
    verify_anchors(grid)
    textures = paint_textures()
    write_outputs(grid, textures)
