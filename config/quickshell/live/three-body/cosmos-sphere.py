#!/usr/bin/env python3
"""cosmos-sphere.py [out file]: cosmos-sphere.mesh, the geometry of Cosmos.qml's background: a latitude-longitude
sphere of radius 1, 128 x 64 cells, its texture coordinates in its vertices (u = longitude, v = latitude, 0 south ..
1 north), drawn as triangles. It is what Cosmos.qml built in JavaScript at every load until November 2026 (about 75 ms):
the same numbers in the same order, so the same geometry exactly. Python's double-precision sin and cos round to the
same 32-bit floats as the JavaScript did. Not run by anything: the .mesh is committed, and this is how it was made.
Deterministic, standard library only:
    python3 cosmos-sphere.py            (writes cosmos-sphere.mesh beside this script)

The file is Qt Quick 3D's mesh format, version 7, laid out as Qt's own writer lays it out (QSSGMesh::Mesh::save, as
balsam writes it): one mesh with id 1, an interleaved vertex buffer (attr_pos 3 x float32, attr_uv0 2 x float32),
uint32 indices, one subset, no morph targets, no levels of detail."""
import math, os, struct, sys

N, M = 128, 64                      # cells round the sphere (longitude) and from pole to pole (latitude)


def sphere():
    """Vertices row by row from the south pole, each row round the sphere and back to its start (the seam has
    two columns, u 0 and u 1); two triangles per cell."""
    pos, uv, idx = [], [], []
    for j in range(M + 1):
        lat = math.pi * (j / M - 0.5)
        y, r = math.sin(lat), math.cos(lat)
        for i in range(N + 1):
            a = 2 * math.pi * i / N
            pos.append((r * math.cos(a), y, r * math.sin(a)))
            uv.append((i / N, j / M))
    for j in range(M):
        for i in range(N):
            p = j * (N + 1) + i
            idx += [p, p + N + 1, p + 1, p + 1, p + N + 1, p + N + 2]
    return pos, uv, idx


# Qt Quick 3D's mesh file (qssgmesh_p.h): component types, draw mode, winding, file ids
FLOAT32, UINT32 = 10, 5
TRIANGLES, COUNTER_CLOCKWISE = 7, 2
MESH_FILE_ID, MESH_FILE_VERSION = 3365961549, 7
MULTI_FILE_ID, MULTI_FILE_VERSION = 555777497, 1


def mesh_bytes(attrs, vertices, indices, subset="sky"):
    """attrs: [(name, components)], all float32, interleaved in that order; vertices: one tuple of floats per vertex
    (all attributes in a row); indices: uint32. Returns the whole file."""
    stride = 4 * sum(n for _, n in attrs)
    vdata = b"".join(struct.pack("<%df" % len(v), *v) for v in vertices)
    idata = struct.pack("<%dI" % len(indices), *indices)
    b = bytearray()
    u32 = lambda *v: b.extend(struct.pack("<%dI" % len(v), *v))
    # Qt's offset tracker pads every section to 4 bytes, and by a whole 4 when it is already aligned
    pad = lambda: b.extend(bytes(4 - len(b) % 4))
    b.extend(struct.pack("<IHHI", MESH_FILE_ID, MESH_FILE_VERSION, 0, 0))      # size filled in below
    u32(0, len(attrs), stride)                  # (legacy offset), vertex buffer entries, stride
    u32(0, len(vdata))                          # (legacy offset), vertex data size
    u32(UINT32, 0, len(idata))                  # index type, (legacy offset), index data size
    u32(0, 1)                                   # (legacy offset), subsets
    u32(0, 0)                                   # (legacy) joints
    u32(TRIANGLES, COUNTER_CLOCKWISE)
    off = 0
    for name, n in attrs:
        u32(0, FLOAT32, n, off)                 # (name offset), type, components, offset in the vertex
        off += 4 * n
    pad()
    for name, n in attrs:
        nm = name.encode() + b"\0"
        u32(len(nm)); b.extend(nm); pad()
    b.extend(vdata); pad()
    b.extend(idata); pad()
    # the subset: all the indices, its bounds (of the positions it draws), its name (UTF-16), no lightmap, no LODs
    p = [vertices[i][:3] for i in indices]
    f32 = lambda x: struct.unpack("<f", struct.pack("<f", x))[0]
    lo = [min(f32(q[k]) for q in p) for k in range(3)]
    hi = [max(f32(q[k]) for q in p) for k in range(3)]
    nm = (subset + "\0").encode("utf-16-le")
    u32(len(indices), 0); b.extend(struct.pack("<6f", *lo, *hi)); u32(0, len(nm) // 2, 0, 0, 0)
    pad(); b.extend(nm); pad()
    pad()                                       # (no LODs)
    pad()                                       # (no morph targets)
    struct.pack_into("<I", b, 8, len(b) - 12)
    # the multi-mesh footer: one mesh, id 1, at offset 0
    table = len(b)
    b.extend(struct.pack("<QII", 0, 1, 0))
    u32(MULTI_FILE_ID, MULTI_FILE_VERSION, table, 1)
    return bytes(b)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "cosmos-sphere.mesh")
    pos, uv, idx = sphere()
    data = mesh_bytes([("attr_pos", 3), ("attr_uv0", 2)], [p + t for p, t in zip(pos, uv)], idx)
    with open(out, "wb") as f:
        f.write(data)
    print(f"{out}: {len(pos)} vertices, {len(idx)} indices, {len(data)} bytes")
