#!/usr/bin/env python3
"""Builds assets/guns/PDW_Bullpup.glb: RIFTLINE's PX-90, a P90-style bullpup PDW.

Same layout as the CC0 Flat Guns models the game already uses: one skinned
mesh (one primitive per flat colour) on a rig with the bones the weapon code
looks for (Trigger, Magazine, Bolt, Attach_Scope, Attach_Muzzle ...).
Units are metres; the muzzle points to -Z, up is +Y.

    python3 tools/make_px90.py
"""
import json
import math
import struct
import os

import numpy as np
import mapbox_earcut as earcut

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "guns", "PDW_Bullpup.glb")

# Flat colours (linear). The game swaps them by brightness:
# < 0.12 sRGB value -> gun metal, 0.12-0.45 -> polymer, > 0.45 -> steel.
MATS = [
    ("M_PCL_Flat_Black", [0.0037, 0.0037, 0.0037]),          # metal
    ("M_PCL_Flat_Grey_Dark", [0.072, 0.072, 0.072]),         # polymer body
    ("M_PCL_Flat_Grey_Darker", [0.033, 0.033, 0.033]),       # polymer, darker parts
    ("M_PCL_Flat_White", [0.78, 0.78, 0.78]),                # steel (magazine rails)
    ("M_PCL_Flat_Yellow.Brass", [0.67, 0.41, 0.025]),        # rounds seen through the magazine
]
BLACK, BODY, DARK, STEEL, BRASS = range(5)

# Bones: name -> position (body space). All unrotated; children of Body.
BONES = [
    ("Body", (0.0, 0.0, 0.0)),
    ("Trigger", (0.0, -0.032, -0.058)),
    ("Selector", (0.0, -0.031, -0.09)),
    ("Stock", (0.0, 0.03, 0.2)),
    ("Bolt", (0.0, 0.055, -0.13)),
    ("Magazine", (0.0, 0.088, -0.01)),
    ("Magazine Release", (0.0, 0.08, 0.17)),
    ("Bolt Release", (0.0, 0.03, -0.02)),
    ("Rear Sights", (0.0, 0.128, 0.03)),
    ("Front Sights", (0.0, 0.128, -0.05)),
    ("Attach_Scope", (0.0, 0.123, -0.005)),
    ("Attach_Rail.Bottom", (0.0, -0.012, 0.1)),
    ("Attach_Muzzle", (0.0, 0.03, -0.272)),
    ("Attach_Rail.Top", (0.0, 0.131, -0.005)),
    ("Attach_Rail.SideLeft", (-0.03, 0.045, -0.12)),
    ("Attach_Rail.SideRight", (0.03, 0.045, -0.12)),
    # Where the Evo kit puts its pieces on this layout (see evo_kit.gd _anchors).
    ("Evo_Core", (0.0, 0.034, 0.075)),
    ("Evo_Plates", (0.0, 0.03, -0.115)),
    ("Evo_Stock", (0.0, 0.022, 0.19)),
    ("Evo_MagTop", (0.0, 0.088, -0.01)),
]
BI = {n: i for i, (n, _) in enumerate(BONES)}

prims = {k: {"p": [], "n": [], "j": []} for k in range(len(MATS))}


def tri(m, a, c, b, joint):
    # (the shape helpers below list corners clockwise seen from outside; swap
    # to glTF's counter-clockwise front faces)
    a, b, c = np.array(a, float), np.array(b, float), np.array(c, float)
    n = np.cross(b - a, c - a)
    ln = np.linalg.norm(n)
    if ln < 1e-12:
        return
    n /= ln
    P = prims[m]
    for v in (a, b, c):
        P["p"].append(v)
        P["n"].append(n)
        P["j"].append(joint)


def quad(m, a, b, c, d, joint):
    tri(m, a, b, c, joint)
    tri(m, a, c, d, joint)


def rounded(poly, r, steps=3):
    """Round every corner of a closed (z, y) polygon."""
    out = []
    n = len(poly)
    for i in range(n):
        p0 = np.array(poly[i - 1], float)
        p1 = np.array(poly[i], float)
        p2 = np.array(poly[(i + 1) % n], float)
        d0 = p0 - p1
        d2 = p2 - p1
        l0, l2 = np.linalg.norm(d0), np.linalg.norm(d2)
        rr = min(r, l0 * 0.45, l2 * 0.45)
        a = p1 + d0 / l0 * rr
        c = p1 + d2 / l2 * rr
        for k in range(steps + 1):
            t = k / steps
            q = (1 - t) ** 2 * a + 2 * (1 - t) * t * p1 + t * t * c
            out.append(tuple(q))
    return out


def extrude(m, poly, x0, x1, joint, bevel=0.0):
    """Side profile in (z, y), extruded across X from x0 to x1. Optional bevel
    insets the side faces so the edges catch light."""
    poly = [tuple(p) for p in poly]
    area = sum(poly[i][0] * poly[(i + 1) % len(poly)][1] - poly[(i + 1) % len(poly)][0] * poly[i][1] for i in range(len(poly)))
    if area < 0:
        poly = poly[::-1]
    arr = np.array(poly, dtype=np.float64)
    idx = earcut.triangulate_float64(arr, np.array([len(poly)], dtype=np.uint32))
    # inset copy for the bevel
    if bevel > 0:
        c = arr.mean(axis=0)
        ins = []
        n = len(poly)
        for i in range(n):
            p0, p1, p2 = arr[i - 1], arr[i], arr[(i + 1) % n]
            e0 = p1 - p0
            e1 = p2 - p1
            n0 = np.array([e0[1], -e0[0]]) / (np.linalg.norm(e0) + 1e-12)
            n1 = np.array([e1[1], -e1[0]]) / (np.linalg.norm(e1) + 1e-12)
            nn = n0 + n1
            nn /= np.linalg.norm(nn) + 1e-12
            ins.append(p1 - nn * bevel)
        ins = np.array(ins)
    else:
        ins = arr
    def V(p, x):
        return (x, p[1], p[0])
    for side, x, xo in ((0, x0, x0 + bevel), (1, x1, x1 - bevel)):
        for t in range(0, len(idx), 3):
            a, b, cc = ins[idx[t]], ins[idx[t + 1]], ins[idx[t + 2]]
            if side == 1:
                tri(m, V(a, x), V(b, x), V(cc, x), joint)
            else:
                tri(m, V(a, x), V(cc, x), V(b, x), joint)
    n = len(poly)
    for i in range(n):
        p, q = arr[i], arr[(i + 1) % n]
        pi, qi = ins[i], ins[(i + 1) % n]
        if bevel > 0:
            quad(m, V(pi, x0), V(qi, x0), V(q, x0 + bevel), V(p, x0 + bevel), joint)
            quad(m, V(p, x0 + bevel), V(q, x0 + bevel), V(q, x1 - bevel), V(p, x1 - bevel), joint)
            quad(m, V(p, x1 - bevel), V(q, x1 - bevel), V(qi, x1), V(pi, x1), joint)
        else:
            quad(m, V(p, x0), V(q, x0), V(q, x1), V(p, x1), joint)


def extrude_holes(m, outer, holes, x0, x1, joint):
    """Like extrude() (no bevel) but the profile can have holes."""
    def ccw(poly, want):
        area = sum(poly[i][0] * poly[(i + 1) % len(poly)][1] - poly[(i + 1) % len(poly)][0] * poly[i][1] for i in range(len(poly)))
        return poly if (area > 0) == want else poly[::-1]
    outer = ccw([tuple(p) for p in outer], True)
    holes = [ccw([tuple(p) for p in h], False) for h in holes]
    allp = outer + [p for h in holes for p in h]
    ends = [len(outer)]
    for h in holes:
        ends.append(ends[-1] + len(h))
    arr = np.array(allp, np.float64)
    idx = earcut.triangulate_float64(arr, np.array(ends, np.uint32))
    def V(p, x):
        return (x, p[1], p[0])
    for t in range(0, len(idx), 3):
        a, b, c = arr[idx[t]], arr[idx[t + 1]], arr[idx[t + 2]]
        tri(m, V(a, x1), V(b, x1), V(c, x1), joint)
        tri(m, V(a, x0), V(c, x0), V(b, x0), joint)
    for loop in [outer] + holes:
        n = len(loop)
        for i in range(n):
            p, q = loop[i], loop[(i + 1) % n]
            quad(m, V(p, x0), V(q, x0), V(q, x1), V(p, x1), joint)


def box(m, c, s, joint):
    cz, cy = c[2], c[1]
    hz, hy = s[2] / 2, s[1] / 2
    extrude(m, [(cz - hz, cy - hy), (cz + hz, cy - hy), (cz + hz, cy + hy), (cz - hz, cy + hy)], c[0] - s[0] / 2, c[0] + s[0] / 2, joint)


def cyl_z(m, c, r, z0, z1, joint, sides=14, cap0=True, cap1=True):
    pts = [(c[0] + math.cos(2 * math.pi * i / sides) * r, c[1] + math.sin(2 * math.pi * i / sides) * r) for i in range(sides)]
    for i in range(sides):
        (x0, y0), (x1, y1) = pts[i], pts[(i + 1) % sides]
        quad(m, (x0, y0, z1), (x1, y1, z1), (x1, y1, z0), (x0, y0, z0), joint)
        if cap0:
            tri(m, (c[0], c[1], z0), (x0, y0, z0), (x1, y1, z0), joint)
        if cap1:
            tri(m, (c[0], c[1], z1), (x1, y1, z1), (x0, y0, z1), joint)


def cyl_x(m, c, r, x0, x1, joint, sides=12):
    if x0 > x1:
        x0, x1 = x1, x0
    pts = [(c[1] + math.cos(2 * math.pi * i / sides) * r, c[2] + math.sin(2 * math.pi * i / sides) * r) for i in range(sides)]
    for i in range(sides):
        (y0, z0), (y1, z1) = pts[i], pts[(i + 1) % sides]
        quad(m, (x1, y0, z0), (x1, y1, z1), (x0, y1, z1), (x0, y0, z0), joint)
        tri(m, (x0, c[1], c[2]), (x0, y0, z0), (x0, y1, z1), joint)
        tri(m, (x1, c[1], c[2]), (x1, y1, z1), (x1, y0, z0), joint)


B = BI["Body"]
W = 0.028  # half width of the shell

# --- Main shell: long rounded slab, sloping nose, rounded butt --------------
shell = rounded([
    (-0.175, 0.012), (-0.168, 0.058), (-0.14, 0.072), (0.2, 0.072), (0.238, 0.055),
    (0.245, 0.0), (0.23, -0.018), (0.02, -0.018), (-0.03, -0.012), (-0.12, -0.012),
], 0.014, 3)
extrude(BODY, shell, -W, W, B, bevel=0.004)
# Front of the shell: darker ventilated nose cap around the barrel.
nose = rounded([(-0.19, 0.016), (-0.172, 0.012), (-0.168, 0.058), (-0.182, 0.052)], 0.004, 2)
extrude(DARK, nose, -W * 0.86, W * 0.86, B)
# Lower body: the P90's grip loop as one piece, a thumb hole through it and
# the pistol grip as its rear post.
lower = rounded([
    (-0.16, 0.012), (0.03, 0.0), (0.034, -0.02), (0.03, -0.094), (0.008, -0.108),
    (-0.13, -0.088), (-0.156, -0.066), (-0.164, -0.02),
], 0.012, 4)
hole = rounded([(-0.134, -0.024), (-0.03, -0.026), (-0.016, -0.076), (-0.118, -0.07)], 0.014, 4)
extrude_holes(BODY, lower, [hole], -W * 0.8, W * 0.8, B)
# Rubberised grip panels on the rear post, and the front of the loop.
for sx in (-1, 1):
    gp = rounded([(-0.01, -0.03), (0.022, -0.03), (0.02, -0.094), (0.0, -0.1)], 0.006, 2)
    xo = sx * W * 0.8
    extrude(DARK, gp, min(xo, xo + sx * 0.002), max(xo, xo + sx * 0.002), B)
    fp = rounded([(-0.152, -0.03), (-0.138, -0.03), (-0.126, -0.075), (-0.14, -0.079)], 0.004, 2)
    extrude(DARK, fp, min(xo, xo + sx * 0.002), max(xo, xo + sx * 0.002), B)
# Trigger
extrude(BLACK, [(-0.064, -0.018), (-0.056, -0.018), (-0.05, -0.05), (-0.058, -0.052)], -0.0035, 0.0035, BI["Trigger"])
# Ambidextrous selector disc under the trigger.
cyl_x(BLACK, (0, -0.031, -0.09), 0.006, -0.02, 0.02, BI["Selector"], 12)

# --- Top magazine (slides back to reload) -------------------------------------
M = BI["Magazine"]
mag = rounded([(-0.19, 0.072), (-0.19, 0.094), (-0.17, 0.104), (0.165, 0.104), (0.172, 0.094), (0.172, 0.072)], 0.006, 2)
extrude(DARK, mag, -0.024, 0.024, M, bevel=0.002)
# Windows show the rounds: brass band and steel feed rails along each side.
for sx in (-1, 1):
    x = sx * 0.0245
    box(BRASS, (x, 0.088, -0.01), (0.002, 0.009, 0.3), M)
    box(STEEL, (x * 1.02, 0.0975, -0.01), (0.0015, 0.0025, 0.32), M)
    box(STEEL, (x * 1.02, 0.0785, -0.01), (0.0015, 0.0025, 0.32), M)
# Magazine catch at the rear.
box(BLACK, (0, 0.08, 0.176), (0.02, 0.014, 0.012), BI["Magazine Release"])

# --- Optic rail / sight housing on top -------------------------------------------
hood = rounded([(-0.07, 0.104), (-0.06, 0.124), (0.045, 0.124), (0.06, 0.104)], 0.006, 2)
extrude(BLACK, hood, -0.016, 0.016, B, bevel=0.002)
box(BLACK, (0, 0.128, -0.005), (0.022, 0.006, 0.1), B)   # rail
for k in range(7):
    box(DARK, (0, 0.1315, -0.05 + k * 0.015), (0.022, 0.002, 0.006), B)

# --- Barrel and flash hider -------------------------------------------------------
cyl_z(BLACK, (0, 0.03), 0.0085, -0.25, -0.17, B, 14)
cyl_z(BLACK, (0, 0.03), 0.012, -0.274, -0.248, B, 16)
for k in range(4):
    a = k * math.pi / 2 + math.pi / 4
    box(DARK, (math.cos(a) * 0.0122, 0.03 + math.sin(a) * 0.0122, -0.262), (0.004, 0.004, 0.02), B)

# --- Charging handles on both sides (bolt) ---------------------------------------
for sx in (-1, 1):
    cyl_x(BLACK, (0, 0.055, -0.135), 0.0065, sx * W, sx * (W + 0.012), BI["Bolt"], 10)
    box(DARK, (sx * (W + 0.001), 0.055, -0.08), (0.003, 0.006, 0.11), B)   # charging slot

# --- Details: ejection chute under the butt, sling loops, grooves, butt pad --------
box(BLACK, (0, -0.02, 0.1), (0.026, 0.004, 0.07), B)
for sx in (-1, 1):
    for k in range(3):
        box(DARK, (sx * (W + 0.0005), 0.02 + k * 0.012, 0.12), (0.002, 0.004, 0.13), B)
    cyl_x(BLACK, (0, 0.006, 0.215), 0.006, sx * W, sx * (W + 0.006), B, 8)
pad = rounded([(0.236, 0.058), (0.246, 0.055), (0.254, 0.0), (0.24, -0.02), (0.232, -0.016), (0.244, 0.0)], 0.004, 2)
extrude(BLACK, pad, -W * 0.92, W * 0.92, BI["Stock"])


# --- Write the glTF ----------------------------------------------------------------
def write():
    nodes = []
    for name, pos in BONES:
        nodes.append({"name": name, "translation": list(pos)})
    nodes[0]["children"] = list(range(1, len(BONES)))
    # child translations are relative to Body (at origin): fine as is.
    mesh_node = len(nodes)
    nodes.append({"name": "PDW_Bullpup", "mesh": 0, "skin": 0})
    nodes.append({"name": "PDW_Bullpup.Rig", "children": [mesh_node, 0]})
    bin_ = bytearray()
    views, accs = [], []

    def add(arr, ctype, typ, target=None, minmax=False):
        nonlocal bin_
        while len(bin_) % 4:
            bin_ += b"\0"
        off = len(bin_)
        data = arr.tobytes()
        bin_ += data
        v = {"buffer": 0, "byteOffset": off, "byteLength": len(data)}
        if target:
            v["target"] = target
        views.append(v)
        a = {"bufferView": len(views) - 1, "componentType": ctype, "count": int(arr.shape[0]), "type": typ}
        if minmax:
            a["min"] = arr.min(axis=0).tolist()
            a["max"] = arr.max(axis=0).tolist()
        accs.append(a)
        return len(accs) - 1

    prim_list = []
    for m, P in prims.items():
        if not P["p"]:
            continue
        pos = np.array(P["p"], np.float32)
        nrm = np.array(P["n"], np.float32)
        uv = np.zeros((len(pos), 2), np.float32)
        uv[:, 0] = pos[:, 2] * 4.0 + 0.5
        uv[:, 1] = pos[:, 1] * 4.0 + 0.5
        jo = np.zeros((len(pos), 4), np.uint8)
        jo[:, 0] = np.array(P["j"], np.uint8)
        we = np.zeros((len(pos), 4), np.float32)
        we[:, 0] = 1.0
        prim_list.append({"attributes": {
            "POSITION": add(pos, 5126, "VEC3", 34962, True),
            "NORMAL": add(nrm, 5126, "VEC3", 34962),
            "TEXCOORD_0": add(uv, 5126, "VEC2", 34962),
            "JOINTS_0": add(jo, 5121, "VEC4", 34962),
            "WEIGHTS_0": add(we, 5126, "VEC4", 34962),
        }, "material": m})
    ibm = []
    for name, pos in BONES:
        mtx = np.eye(4, dtype=np.float32)
        mtx[:3, 3] = -np.array(pos, np.float32)
        ibm.append(mtx.T.flatten())   # column-major
    ibm_acc = add(np.array(ibm, np.float32).reshape(-1, 16), 5126, "MAT4")
    gl = {
        "asset": {"version": "2.0", "generator": "RIFTLINE tools/make_px90.py"},
        "scene": 0, "scenes": [{"name": "Scene", "nodes": [len(nodes) - 1]}],
        "nodes": nodes,
        "materials": [{"name": n, "pbrMetallicRoughness": {"baseColorFactor": c + [1], "metallicFactor": 0}} for n, c in MATS],
        "meshes": [{"name": "PDW_Bullpup", "primitives": prim_list}],
        "skins": [{"name": "PDW_Bullpup.Rig", "joints": list(range(len(BONES))), "inverseBindMatrices": ibm_acc}],
        "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(bin_)}],
    }
    js = json.dumps(gl, separators=(",", ":")).encode()
    while len(js) % 4:
        js += b" "
    while len(bin_) % 4:
        bin_ += b"\0"
    total = 12 + 8 + len(js) + 8 + len(bin_)
    with open(OUT, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(bin_), 0x004E4942) + bytes(bin_))
    print("wrote", OUT, sum(len(P["p"]) for P in prims.values()) // 3, "triangles")


write()
