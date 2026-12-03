"""Convert a simple COLLADA (.dae) model, such as 0 A.D.'s building meshes, to glTF with one
textured material (and its .bin), for scripts/art_import.gd (Godot reads glTF at run time, not COLLADA, and
Blender 5 no longer imports it).

    python3 -I tools/dae2gltf.py in.dae out.gltf.json texture.jpg.bin

Every <instance_geometry> in the visual scene is placed by its nodes' transforms (matrix or
translate/rotate/scale) and merged into one mesh; triangles, polylist and polygons are read
(polygons fanned into triangles); a Z-up file is turned Y-up; the material is opaque (0 A.D.
keeps the player colour mask in the texture's alpha). Only the standard library is used.
The game's models are named .gltf.json and their textures .jpg.bin: Godot imports neither, so a
release build ships them as they are (export_presets include_filter) for GLTFDocument to read.
"""
import json, math, struct, sys
import xml.etree.ElementTree as ET

NS = {"c": "http://www.collada.org/2005/11/COLLADASchema"}


def floats(t):
    return [float(x) for x in (t or "").split()]


def mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


IDENT = [[1.0 if i == j else 0.0 for j in range(4)] for i in range(4)]


def node_xf(node):
    m = IDENT
    for ch in node:
        tag = ch.tag.split("}")[1]
        v = floats(ch.text)
        if tag == "matrix":
            t = [v[0:4], v[4:8], v[8:12], v[12:16]]
        elif tag == "translate":
            t = [[1, 0, 0, v[0]], [0, 1, 0, v[1]], [0, 0, 1, v[2]], [0, 0, 0, 1]]
        elif tag == "scale":
            t = [[v[0], 0, 0, 0], [0, v[1], 0, 0], [0, 0, v[2], 0], [0, 0, 0, 1]]
        elif tag == "rotate":
            x, y, z, a = v[0], v[1], v[2], math.radians(v[3])
            n = math.sqrt(x * x + y * y + z * z) or 1.0
            x, y, z = x / n, y / n, z / n
            c, s, C = math.cos(a), math.sin(a), 1 - math.cos(a)
            t = [[c + x * x * C, x * y * C - z * s, x * z * C + y * s, 0],
                 [y * x * C + z * s, c + y * y * C, y * z * C - x * s, 0],
                 [z * x * C - y * s, z * y * C + x * s, c + z * z * C, 0], [0, 0, 0, 1]]
        else:
            continue
        m = mat_mul(m, t)
    return m


def apply(m, p, w):
    return [m[i][0] * p[0] + m[i][1] * p[1] + m[i][2] * p[2] + m[i][3] * w for i in range(3)]


def read_geometry(root, gid):
    geo = root.find(".//c:library_geometries/c:geometry[@id='%s']" % gid, NS)
    mesh = geo.find("c:mesh", NS)
    sources = {}
    for s in mesh.findall("c:source", NS):
        arr = floats(s.find("c:float_array", NS).text)
        acc = s.find(".//c:accessor", NS)
        stride = int(acc.get("stride", "1"))
        sources[s.get("id")] = [arr[i:i + stride] for i in range(0, len(arr), stride)]
    vmap = {}
    for v in mesh.findall("c:vertices", NS):
        for inp in v.findall("c:input", NS):
            if inp.get("semantic") == "POSITION":
                vmap[v.get("id")] = inp.get("source")[1:]
    tris = []  # [(pos, normal, uv)] * 3
    for prim in list(mesh):
        tag = prim.tag.split("}")[1]
        if tag not in ("triangles", "polylist", "polygons"):
            continue
        inputs = prim.findall("c:input", NS)
        width = max(int(i.get("offset")) for i in inputs) + 1
        sem = {}
        for i in inputs:
            name, src = i.get("semantic"), i.get("source")[1:]
            if name == "VERTEX":
                sem["POS"] = (int(i.get("offset")), sources[vmap[src]])
            elif name == "NORMAL":
                sem["NRM"] = (int(i.get("offset")), sources[src])
            elif name == "TEXCOORD" and "UV" not in sem:
                sem["UV"] = (int(i.get("offset")), sources[src])
        if tag == "polygons":
            polys = [[int(x) for x in p.text.split()] for p in prim.findall("c:p", NS)]
            polys = [[p[k:k + width] for k in range(0, len(p), width)] for p in polys]
        else:
            idx = [int(x) for x in prim.find("c:p", NS).text.split()]
            corners = [idx[k:k + width] for k in range(0, len(idx), width)]
            counts = [3] * (len(corners) // 3) if tag == "triangles" else [int(x) for x in prim.find("c:vcount", NS).text.split()]
            polys, at = [], 0
            for n in counts:
                polys.append(corners[at:at + n])
                at += n

        def corner(c):
            out = {}
            for k, (off, data) in sem.items():
                out[k] = data[c[off]]
            return out

        for p in polys:
            for k in range(1, len(p) - 1):
                tris.append([corner(p[0]), corner(p[k]), corner(p[k + 1])])
    return tris


def main():
    src, dst, tex = sys.argv[1], sys.argv[2], sys.argv[3]
    root = ET.parse(src).getroot()
    up = (root.findtext(".//c:asset/c:up_axis", "Y_UP", NS) or "Y_UP").strip()
    unit = float(root.find(".//c:asset/c:unit", NS).get("meter", "1")) if root.find(".//c:asset/c:unit", NS) is not None else 1.0
    pos, nrm, uv = [], [], []

    def walk(node, m):
        m = mat_mul(m, node_xf(node))
        for ig in node.findall("c:instance_geometry", NS):
            for tri in read_geometry(root, ig.get("url")[1:]):
                for c in tri:
                    p = apply(m, c["POS"], 1.0)
                    n = apply(m, c.get("NRM", [0, 0, 1]), 0.0)
                    if up == "Z_UP":
                        p, n = [p[0], p[2], -p[1]], [n[0], n[2], -n[1]]
                    ln = math.sqrt(sum(x * x for x in n)) or 1.0
                    pos.append([x * unit for x in p])
                    nrm.append([x / ln for x in n])
                    t = c.get("UV", [0, 0])
                    uv.append([t[0], 1.0 - t[1]])
        for ch in node.findall("c:node", NS):
            walk(ch, m)

    for vs in root.findall(".//c:library_visual_scenes/c:visual_scene", NS):
        for n in vs.findall("c:node", NS):
            walk(n, IDENT)
    # a mirrored transform flips the winding: keep faces pointing the way their normals do
    for i in range(0, len(pos), 3):
        a, b, c = pos[i], pos[i + 1], pos[i + 2]
        e1 = [b[k] - a[k] for k in range(3)]
        e2 = [c[k] - a[k] for k in range(3)]
        fn = [e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]]
        avg = [nrm[i][k] + nrm[i + 1][k] + nrm[i + 2][k] for k in range(3)]
        if sum(fn[k] * avg[k] for k in range(3)) < 0:
            for arr in (pos, nrm, uv):
                arr[i + 1], arr[i + 2] = arr[i + 2], arr[i + 1]
    blob = b"".join(struct.pack("<3f", *p) for p in pos)
    blob += b"".join(struct.pack("<3f", *n) for n in nrm)
    blob += b"".join(struct.pack("<2f", *t) for t in uv)
    stem = dst[:-len(".gltf.json")] if dst.endswith(".gltf.json") else dst.rsplit(".", 1)[0]
    bin_name = stem.rsplit("/", 1)[-1] + ".bin"  # (beside the .gltf)
    with open(stem + ".bin", "wb") as f:
        f.write(blob)
    n = len(pos)
    mn = [min(p[k] for p in pos) for k in range(3)]
    mx = [max(p[k] for p in pos) for k in range(3)]
    gl = {
        "asset": {"version": "2.0", "generator": "era_of_savagery tools/dae2gltf.py"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": src.rsplit("/", 1)[-1][:-4]}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "material": 0}]}],
        "materials": [{"name": "skin", "alphaMode": "OPAQUE", "doubleSided": True,
                       "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": 0.9}}],
        "textures": [{"source": 0}], "images": [{"uri": tex, "mimeType": "image/jpeg" if ".jpg" in tex.lower() or ".jpeg" in tex.lower() else "image/png"}],
        "buffers": [{"byteLength": len(blob), "uri": bin_name}],
        "bufferViews": [{"buffer": 0, "byteOffset": 0, "byteLength": n * 12},
                        {"buffer": 0, "byteOffset": n * 12, "byteLength": n * 12},
                        {"buffer": 0, "byteOffset": n * 24, "byteLength": n * 8}],
        "accessors": [{"bufferView": 0, "componentType": 5126, "count": n, "type": "VEC3", "min": mn, "max": mx},
                      {"bufferView": 1, "componentType": 5126, "count": n, "type": "VEC3"},
                      {"bufferView": 2, "componentType": 5126, "count": n, "type": "VEC2"}],
    }
    with open(dst, "w") as f:
        json.dump(gl, f)
    print("%s: %d triangles, %s..%s" % (dst, n // 3, [round(x, 2) for x in mn], [round(x, 2) for x in mx]))


if __name__ == "__main__":
    main()
