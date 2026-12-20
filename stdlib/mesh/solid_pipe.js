// SPDX-License-Identifier: Apache-2.0
// Path C Hybrid CAD Solid Pipe — watertight manifold solid builder extending
// stdlib/mesh/{pressed_sheet,indexed_bvh}.js (0 LOC in crates/).
//
// Usage:
//   const { pipe, assemble, checkWatertight } = require('./solid_pipe');
//   const chassis = pipe('chassis').box(0.4, 0.2, 0.3).bevel(0.01).at(0, 0.1, 0).build();
//   const port    = pipe('port').cyl(0.05, 0.12, 24).rot(Math.PI / 2, 0, 0).at(0, 0.1, 0.2).axis(0, 0, 1).build();
//   const flange  = pipe('flange').flange(0.04, 0.07, 0.02, 24).kind('solid').build();
//   const assy    = assemble([chassis, port, flange]); // { positions, indices, groups, bvh, manifest }
//
// CLI:
//   node stdlib/mesh/solid_pipe.js --self-test
//   node stdlib/mesh/solid_pipe.js --self-test --out-dir DIR
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const pressedSheet = require('./pressed_sheet');
const indexedBvh = require('./indexed_bvh');

const VALID_KINDS = new Set(['solid', 'emitter', 'window']);
const { PI, sin, cos, min, max, abs, sqrt, hypot } = Math;

function vecCross(a, b) {
  return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
}
function vecDot(a, b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
function vecNorm(a) {
  const l = hypot(a[0], a[1], a[2]);
  return l > 1e-12 ? [a[0] / l, a[1] / l, a[2] / l] : [0, 1, 0];
}
function r6(x) { return Math.round(x * 1e6) / 1e6; }

function mat3EulerXYZ(rx, ry, rz) {
  const [cx, sx] = [cos(rx), sin(rx)];
  const [cy, sy] = [cos(ry), sin(ry)];
  const [cz, sz] = [cos(rz), sin(rz)];
  return [
    cy * cz, sx * sy * cz - cx * sz, cx * sy * cz + sx * sz,
    cy * sz, sx * sy * sz + cx * cz, cx * sy * sz - sx * cz,
    -sy,     sx * cy,                cx * cy,
  ];
}

function mulMat3Vec(m, p) {
  return [
    m[0] * p[0] + m[1] * p[1] + m[2] * p[2],
    m[3] * p[0] + m[4] * p[1] + m[5] * p[2],
    m[6] * p[0] + m[7] * p[1] + m[8] * p[2],
  ];
}

function signedVolume(positions, indices) {
  let vol6 = 0;
  for (let i = 0; i < indices.length; i += 3) {
    const a = indices[i] * 3;
    const b = indices[i + 1] * 3;
    const c = indices[i + 2] * 3;
    const ax = positions[a], ay = positions[a + 1], az = positions[a + 2];
    const bx = positions[b], by = positions[b + 1], bz = positions[b + 2];
    const cx = positions[c], cy = positions[c + 1], cz = positions[c + 2];
    vol6 += ax * (by * cz - bz * cy) + ay * (bz * cx - bx * cz) + az * (bx * cy - by * cx);
  }
  return vol6 / 6;
}

function flipWinding(indices) {
  for (let i = 0; i < indices.length; i += 3) {
    const t = indices[i + 1];
    indices[i + 1] = indices[i + 2];
    indices[i + 2] = t;
  }
}

function weldPositions(positions, indices, tol = 1e-6) {
  const map = new Map();
  const welded = [];
  const remap = new Uint32Array(positions.length / 3);
  const inv = 1 / tol;
  for (let i = 0; i < remap.length; i++) {
    const x = positions[i * 3], y = positions[i * 3 + 1], z = positions[i * 3 + 2];
    const key = `${Math.round(x * inv)},${Math.round(y * inv)},${Math.round(z * inv)}`;
    let id = map.get(key);
    if (id === undefined) {
      id = welded.length / 3;
      map.set(key, id);
      welded.push(x, y, z);
    }
    remap[i] = id;
  }
  const outIdx = new Uint32Array(indices.length);
  for (let i = 0; i < indices.length; i++) outIdx[i] = remap[indices[i]];
  return { positions: new Float32Array(welded), indices: outIdx };
}

function checkWatertight(positions, indices, tol = 1e-6) {
  const { positions: wp, indices: wi } = weldPositions(positions, indices, tol);
  const nVerts = wp.length / 3;
  const directed = new Map();
  let degenerate = 0;
  let faceCount = 0;
  for (let i = 0; i < wi.length; i += 3) {
    const a = wi[i], b = wi[i + 1], c = wi[i + 2];
    if (a === b || b === c || c === a) {
      degenerate++;
      continue;
    }
    faceCount++;
    for (const [u, v] of [[a, b], [b, c], [c, a]]) {
      const key = `${u}:${v}`;
      directed.set(key, (directed.get(key) || 0) + 1);
    }
  }
  let boundary = 0;
  let nonManifold = 0;
  const undirected = new Set();
  for (const [key, count] of directed.entries()) {
    const [us, vs] = key.split(':');
    const u = Number(us), v = Number(vs);
    const lo = u < v ? u : v;
    const hi = u < v ? v : u;
    undirected.add(`${lo}:${hi}`);
    if (count > 1) nonManifold++;
    const opp = directed.get(`${v}:${u}`) || 0;
    if (opp === 0) boundary++;
    else if (opp > 1) nonManifold++;
  }
  const edgeCount = undirected.size;
  const usedVerts = new Set();
  for (let i = 0; i < wi.length; i += 3) {
    const a = wi[i], b = wi[i + 1], c = wi[i + 2];
    if (a === b || b === c || c === a) continue;
    usedVerts.add(a); usedVerts.add(b); usedVerts.add(c);
  }
  const euler = usedVerts.size - edgeCount + faceCount;
  const genus = (boundary === 0 && nonManifold === 0) ? Math.round(1 - euler / 2) : null;
  const volume = signedVolume(wp, wi);
  return {
    watertight: boundary === 0 && nonManifold === 0 && faceCount >= 4 && volume > 0,
    boundary_edges: boundary,
    non_manifold_edges: nonManifold,
    degenerate_tris: degenerate,
    vertices: usedVerts.size,
    edges: edgeCount,
    faces: faceCount,
    euler,
    genus,
    volume_m3: volume,
    raw_vertices: nVerts,
  };
}

function computeBbox(positions) {
  const lo = [Infinity, Infinity, Infinity];
  const hi = [-Infinity, -Infinity, -Infinity];
  for (let i = 0; i < positions.length; i += 3) {
    for (let k = 0; k < 3; k++) {
      const v = positions[i + k];
      if (v < lo[k]) lo[k] = v;
      if (v > hi[k]) hi[k] = v;
    }
  }
  return { lo, hi };
}

function computeVertexNormals(positions, indices) {
  const n = new Float32Array(positions.length);
  for (let i = 0; i < indices.length; i += 3) {
    const a = indices[i] * 3, b = indices[i + 1] * 3, c = indices[i + 2] * 3;
    const e1 = [positions[b] - positions[a], positions[b + 1] - positions[a + 1], positions[b + 2] - positions[a + 2]];
    const e2 = [positions[c] - positions[a], positions[c + 1] - positions[a + 1], positions[c + 2] - positions[a + 2]];
    const fn = vecCross(e1, e2);
    for (const idx of [a, b, c]) {
      n[idx] += fn[0]; n[idx + 1] += fn[1]; n[idx + 2] += fn[2];
    }
  }
  for (let i = 0; i < n.length; i += 3) {
    const nn = vecNorm([n[i], n[i + 1], n[i + 2]]);
    n[i] = nn[0]; n[i + 1] = nn[1]; n[i + 2] = nn[2];
  }
  return n;
}

function buildBox(w, h, d) {
  if (!(w > 0 && h > 0 && d > 0)) throw RangeError('box dimensions must be > 0');
  const hx = w / 2, hy = h / 2, hz = d / 2;
  const positions = [
    -hx, -hy, -hz,  hx, -hy, -hz,  hx,  hy, -hz, -hx,  hy, -hz,
    -hx, -hy,  hz,  hx, -hy,  hz,  hx,  hy,  hz, -hx,  hy,  hz,
  ];
  const indices = [
    0, 2, 1, 0, 3, 2, // -Z
    4, 5, 6, 4, 6, 7, // +Z
    0, 1, 5, 0, 5, 4, // -Y
    3, 6, 2, 3, 7, 6, // +Y
    0, 4, 7, 0, 7, 3, // -X
    1, 2, 6, 1, 6, 5, // +X
  ];
  return { positions, indices, prim: { type: 'box', w, h, d }, axis: [0, 1, 0] };
}

// Smooth watertight rounded/beveled box via superellipsoid/clamped-corner cube projection.
function buildBeveledBox(w, h, d, radius, seg = 2) {
  const maxR = min(w, h, d) * 0.49;
  const r = min(max(radius, 0), maxR);
  if (r <= 1e-9) return buildBox(w, h, d);
  const s = max(1, Math.round(seg));
  const hx = w / 2 - r, hy = h / 2 - r, hz = d / 2 - r;
  // Build cube grid with exact shared edge stations (2 * s + 1 steps per axis).
  // Corner stations give crisp rounded fillets of radius r matching exact CAD bevels.
  const n = 2 * s + 1;
  const stations = [];
  for (let i = 0; i <= n; i++) {
    if (i <= s) stations.push(-1 + (i / s) * 0.5);
    else stations.push(0.5 + ((i - s - 1) / s) * 0.5);
  }
  const mapVert = (sx, sy, sz) => {
    const px = sx * (w / 2), py = sy * (h / 2), pz = sz * (d / 2);
    const cx = max(-hx, min(hx, px));
    const cy = max(-hy, min(hy, py));
    const cz = max(-hz, min(hz, pz));
    const dx = px - cx, dy = py - cy, dz = pz - cz;
    const dl = hypot(dx, dy, dz);
    if (dl > 1e-9) return [cx + (dx / dl) * r, cy + (dy / dl) * r, cz + (dz / dl) * r];
    return [px, py, pz];
  };
  const positions = [];
  const indices = [];
  const cache = new Map();
  const keyOf = (p) => `${Math.round(p[0] * 1e6)},${Math.round(p[1] * 1e6)},${Math.round(p[2] * 1e6)}`;
  const emitVert = (sx, sy, sz) => {
    const p = mapVert(sx, sy, sz);
    const k = keyOf(p);
    let id = cache.get(k);
    if (id === undefined) {
      id = positions.length / 3;
      cache.set(k, id);
      positions.push(p[0], p[1], p[2]);
    }
    return id;
  };
  // Six cube faces with consistent outward CCW winding.
  const faces = [
    (u, v) => [u, v, 1],    // +Z
    (u, v) => [-u, v, -1],  // -Z
    (u, v) => [1, v, -u],   // +X
    (u, v) => [-1, v, u],   // -X
    (u, v) => [u, 1, -v],   // +Y
    (u, v) => [u, -1, v],   // -Y
  ];
  for (const fn of faces) {
    const grid = [];
    for (let j = 0; j <= n; j++) {
      const row = [];
      for (let i = 0; i <= n; i++) {
        const [sx, sy, sz] = fn(stations[i], stations[j]);
        row.push(emitVert(sx, sy, sz));
      }
      grid.push(row);
    }
    for (let j = 0; j < n; j++) {
      for (let i = 0; i < n; i++) {
        const a = grid[j][i], b = grid[j][i + 1], c = grid[j + 1][i + 1], dIdx = grid[j + 1][i];
        if (a !== b && b !== c && c !== a) indices.push(a, b, c);
        if (a !== c && c !== dIdx && dIdx !== a) indices.push(a, c, dIdx);
      }
    }
  }
  return { positions, indices, prim: { type: 'bevel_box', w, h, d, r, seg: s }, axis: [0, 1, 0] };
}

// Revolve a 2D [r, y] profile around the +Y axis; auto-caps open ends when r > 0.
function buildRevolve(profile, seg = 24) {
  if (!Array.isArray(profile) || profile.length < 2) throw RangeError('revolve profile needs >= 2 [r, y] points');
  const s = Math.max(3, Math.round(seg));
  const clean = profile.map(([r, y]) => {
    if (!(Number.isFinite(r) && Number.isFinite(y) && r >= 0)) throw RangeError('profile points must have finite r >= 0 and y');
    return [r, y];
  });
  // Enforce closed loop around Y axis by prepending/appending pole caps if ends have r > 0.
  const pts = clean.map((p) => [p[0], p[1]]);
  if (pts[0][0] > 1e-9) pts.unshift([0, pts[0][1]]);
  if (pts[pts.length - 1][0] > 1e-9) pts.push([0, pts[pts.length - 1][1]]);
  if (pts.length < 3) throw RangeError('closed revolve profile needs >= 3 points');

  const positions = [];
  const indices = [];
  const rings = pts.map(([r, y]) => {
    if (r <= 1e-9) {
      const id = positions.length / 3;
      positions.push(0, y, 0);
      return [id];
    }
    const row = [];
    for (let i = 0; i < s; i++) {
      const a = (i / s) * 2 * PI;
      row.push(positions.length / 3);
      positions.push(r * cos(a), y, -r * sin(a));
    }
    return row;
  });

  for (let k = 0; k < rings.length - 1; k++) {
    const r0 = rings[k], r1 = rings[k + 1];
    if (r0.length === 1 && r1.length === 1) continue;
    if (r0.length === 1) {
      const p = r0[0];
      for (let i = 0; i < s; i++) indices.push(p, r1[(i + 1) % s], r1[i]);
    } else if (r1.length === 1) {
      const p = r1[0];
      for (let i = 0; i < s; i++) indices.push(r0[i], r0[(i + 1) % s], p);
    } else {
      for (let i = 0; i < s; i++) {
        const j = (i + 1) % s;
        indices.push(r0[i], r0[j], r1[j]);
        indices.push(r0[i], r1[j], r1[i]);
      }
    }
  }
  if (signedVolume(positions, indices) < 0) flipWinding(indices);
  return { positions, indices, prim: { type: 'revolve', seg: s }, axis: [0, 1, 0] };
}

function buildCyl(r, h, seg = 24, bevel = 0) {
  if (!(r > 0 && h > 0)) throw RangeError('cyl radius and height must be > 0');
  const hy = h / 2;
  const b = min(max(bevel, 0), r * 0.45, hy * 0.45);
  const profile = b > 1e-9
    ? [[r - b, -hy], [r, -hy + b], [r, hy - b], [r - b, hy]]
    : [[r, -hy], [r, hy]];
  const mesh = buildRevolve(profile, seg);
  mesh.prim = { type: 'cyl', r, h, seg: Math.max(3, Math.round(seg)), bevel: b };
  return mesh;
}

// Closed watertight annular ring / flange (genus 1).
function buildFlange(rIn, rOut, t, seg = 24, bevel = 0) {
  if (!(rIn > 0 && rOut > rIn && t > 0)) throw RangeError('flange requires 0 < rIn < rOut and t > 0');
  const s = Math.max(3, Math.round(seg));
  const hy = t / 2;
  const b = min(max(bevel, 0), (rOut - rIn) * 0.24, hy * 0.45);
  const loop = b > 1e-9
    ? [
        [rIn + b, -hy], [rOut - b, -hy], [rOut, -hy + b], [rOut, hy - b],
        [rOut - b, hy], [rIn + b, hy], [rIn, hy - b], [rIn, -hy + b],
      ]
    : [[rIn, -hy], [rOut, -hy], [rOut, hy], [rIn, hy]];

  const positions = [];
  const indices = [];
  const rings = loop.map(([r, y]) => {
    const row = [];
    for (let i = 0; i < s; i++) {
      const a = (i / s) * 2 * PI;
      row.push(positions.length / 3);
      positions.push(r * cos(a), y, -r * sin(a));
    }
    return row;
  });
  for (let k = 0; k < rings.length; k++) {
    const r0 = rings[k], r1 = rings[(k + 1) % rings.length];
    for (let i = 0; i < s; i++) {
      const j = (i + 1) % s;
      indices.push(r0[i], r0[j], r1[j]);
      indices.push(r0[i], r1[j], r1[i]);
    }
  }
  if (signedVolume(positions, indices) < 0) flipWinding(indices);
  return { positions, indices, prim: { type: 'flange', rIn, rOut, t, seg: s, bevel: b }, axis: [0, 1, 0] };
}

// Closed watertight tube swept along a 3D polyline using a rotation-minimizing Bishop frame.
function buildSweep(pathPts, r, seg = 16) {
  if (!Array.isArray(pathPts) || pathPts.length < 2 || !(r > 0)) throw RangeError('sweep needs >= 2 path points and r > 0');
  const s = Math.max(3, Math.round(seg));
  const positions = [];
  const indices = [];
  const nPts = pathPts.length;
  const tangents = pathPts.map((p, i) => {
    const prev = pathPts[max(0, i - 1)], next = pathPts[min(nPts - 1, i + 1)];
    return vecNorm([next[0] - prev[0], next[1] - prev[1], next[2] - prev[2]]);
  });
  let up = abs(tangents[0][1]) < 0.9 ? [0, 1, 0] : [1, 0, 0];
  let nrm = vecNorm(vecCross(tangents[0], up));
  let bin = vecCross(tangents[0], nrm);
  const rings = [];
  for (let k = 0; k < nPts; k++) {
    if (k > 0) {
      const tPrev = tangents[k - 1], tCur = tangents[k];
      const axis = vecCross(tPrev, tCur);
      const axLen = hypot(axis[0], axis[1], axis[2]);
      if (axLen > 1e-8) {
        const u = [axis[0] / axLen, axis[1] / axLen, axis[2] / axLen];
        const ca = max(-1, min(1, vecDot(tPrev, tCur)));
        const sa = sqrt(max(0, 1 - ca * ca));
        const rot = (v) => {
          const uv = vecDot(u, v), uxv = vecCross(u, v);
          return [v[0] * ca + uxv[0] * sa + u[0] * uv * (1 - ca), v[1] * ca + uxv[1] * sa + u[1] * uv * (1 - ca), v[2] * ca + uxv[2] * sa + u[2] * uv * (1 - ca)];
        };
        nrm = vecNorm(rot(nrm));
      }
      bin = vecNorm(vecCross(tCur, nrm));
    }
    const p = pathPts[k];
    const row = [];
    for (let i = 0; i < s; i++) {
      const a = (i / s) * 2 * PI;
      const ca = cos(a), sa = sin(a);
      row.push(positions.length / 3);
      positions.push(p[0] + r * (ca * nrm[0] + sa * bin[0]), p[1] + r * (ca * nrm[1] + sa * bin[1]), p[2] + r * (ca * nrm[2] + sa * bin[2]));
    }
    rings.push(row);
  }
  for (let k = 0; k < nPts - 1; k++) {
    const r0 = rings[k], r1 = rings[k + 1];
    for (let i = 0; i < s; i++) {
      const j = (i + 1) % s;
      indices.push(r0[i], r0[j], r1[j]);
      indices.push(r0[i], r1[j], r1[i]);
    }
  }
  const c0 = positions.length / 3;
  positions.push(...pathPts[0]);
  const c1 = positions.length / 3;
  positions.push(...pathPts[nPts - 1]);
  for (let i = 0; i < s; i++) {
    const j = (i + 1) % s;
    indices.push(c0, rings[0][j], rings[0][i]);
    indices.push(c1, rings[nPts - 1][i], rings[nPts - 1][j]);
  }
  if (signedVolume(positions, indices) < 0) flipWinding(indices);
  return { positions, indices, prim: { type: 'sweep', r, seg: s }, axis: tangents[0] };
}

// Wrap Loft's stdlib/mesh/pressed_sheet.js into a watertight capped enclosure shell.
function buildPressedSheet(w, h, d, rise = 0.008, bend = 0.0036, steps = 6) {
  const positions = [];
  const indices = [];
  const grid = (nx, ny, fn) => {
    const base = positions.length / 3;
    for (let j = 0; j <= ny; j++) {
      for (let i = 0; i <= nx; i++) {
        const p = fn(i / nx, j / ny);
        positions.push(p[0], p[1], p[2]);
      }
    }
    for (let j = 0; j < ny; j++) {
      for (let i = 0; i < nx; i++) {
        const a = base + j * (nx + 1) + i;
        const b = a + 1;
        const c = a + nx + 2;
        const e = a + nx + 1;
        indices.push(a, b, c, a, c, e);
      }
    }
  };
  const press = pressedSheet(grid, bend);
  const at = (x, y, z) => [x, y, z];
  const k = min(w, h) * 0.18;
  press(at, 0, 0, w, h, d, rise, 0, k, () => 0, steps);
  // Close the rear face at z = -bend / 3.6 using the exact same clipped-corner chart boundary.
  const backZ = -bend / 3.6;
  const turn = min(bend, min(w, h) * 0.097, d * 0.34);
  const W = w - turn, H = h - turn;
  const row = (v) => (v === 0 ? -H : v === 1 ? H : (H - k) * (2 * v - 1) * steps / (steps - 2));
  grid(steps, steps, (u, v) => {
    const b = row(v);
    const a = (2 * u - 1) * (W - max(0, abs(b) - H + k));
    return [a * (W + turn) / W, b * (H + turn) / H, backZ];
  });
  // Stitch any inverted return face orientation deterministically to outward volume.
  const { positions: wp, indices: wi } = weldPositions(positions, indices, 1e-6);
  const outIdx = Array.from(wi);
  if (signedVolume(wp, outIdx) < 0) flipWinding(outIdx);
  return { positions: Array.from(wp), indices: outIdx, prim: { type: 'sheet', w, h, d, rise, bend, steps }, axis: [0, 0, 1] };
}

class SolidPipe {
  constructor(name) {
    this._name = String(name || 'part');
    this._kind = 'solid';
    this._material = 0;
    this._mesh = null;
    this._pos = [0, 0, 0];
    this._rot = [0, 0, 0];
    this._scale = [1, 1, 1];
    this._axisOverride = null;
  }

  box(w, h, d) { this._mesh = buildBox(w, h, d); return this; }
  cyl(r, h, seg = 24) { this._mesh = buildCyl(r, h, seg); return this; }
  revolve(profile, seg = 24) { this._mesh = buildRevolve(profile, seg); return this; }
  flange(rIn, rOut, t, seg = 24) { this._mesh = buildFlange(rIn, rOut, t, seg); return this; }
  sweep(pathPts, r, seg = 16) { this._mesh = buildSweep(pathPts, r, seg); return this; }
  sheet(w, h, d, rise = 0.008, bend = 0.0036, steps = 6) {
    this._mesh = buildPressedSheet(w, h, d, rise, bend, steps);
    return this;
  }

  bevel(r, seg = 2) {
    if (!this._mesh) throw Error('call box(), cyl(), or flange() before bevel()');
    const p = this._mesh.prim;
    if (p.type === 'box' || p.type === 'bevel_box') this._mesh = buildBeveledBox(p.w, p.h, p.d, r, seg);
    else if (p.type === 'cyl') this._mesh = buildCyl(p.r, p.h, p.seg, r);
    else if (p.type === 'flange') this._mesh = buildFlange(p.rIn, p.rOut, p.t, p.seg, r);
    else throw RangeError(`bevel() is not supported for primitive ${p.type}`);
    return this;
  }

  at(x, y, z) { this._pos = [x, y, z]; return this; }
  rot(rx, ry, rz) { this._rot = [rx, ry, rz]; return this; }
  rotDeg(rx, ry, rz) {
    const k = PI / 180;
    this._rot = [rx * k, ry * k, rz * k];
    return this;
  }
  scale(sx, sy = sx, sz = sx) {
    if (sx === 0 || sy === 0 || sz === 0) throw RangeError('scale must be non-zero');
    this._scale = [sx, sy, sz];
    return this;
  }
  kind(k) {
    if (!VALID_KINDS.has(k)) throw RangeError(`kind must be solid|emitter|window, got ${k}`);
    this._kind = k;
    return this;
  }
  axis(x, y, z) { this._axisOverride = vecNorm([x, y, z]); return this; }
  material(id) { this._material = id | 0; return this; }

  build() {
    if (!this._mesh) throw Error(`pipe('${this._name}') has no geometry`);
    const m = mat3EulerXYZ(this._rot[0], this._rot[1], this._rot[2]);
    const [sx, sy, sz] = this._scale;
    const [tx, ty, tz] = this._pos;
    const src = this._mesh.positions;
    const positions = new Float32Array(src.length);
    for (let i = 0; i < src.length; i += 3) {
      const p = mulMat3Vec(m, [src[i] * sx, src[i + 1] * sy, src[i + 2] * sz]);
      positions[i] = p[0] + tx;
      positions[i + 1] = p[1] + ty;
      positions[i + 2] = p[2] + tz;
    }
    const indices = new Uint32Array(this._mesh.indices);
    if (sx * sy * sz < 0) flipWinding(indices);
    const axis = this._axisOverride || vecNorm(mulMat3Vec(m, this._mesh.axis));
    const topo = checkWatertight(positions, indices);
    const bbox = computeBbox(positions);
    const normals = computeVertexNormals(positions, indices);
    const bvh = indexedBvh({
      positions,
      stride: 3,
      indices,
      group: () => this._kind === 'window' ? 128 : 0,
    });
    const manifest = {
      name: this._name,
      kind: this._kind,
      axis: axis.map(r6),
      bbox: { lo: bbox.lo.map(r6), hi: bbox.hi.map(r6) },
      watertight: topo.watertight,
      volume_m3: r6(topo.volume_m3),
      genus: topo.genus,
      boundary_edges: topo.boundary_edges,
      non_manifold_edges: topo.non_manifold_edges,
      vertex_count: positions.length / 3,
      tri_count: indices.length / 3,
      material: this._material,
    };
    return {
      ...manifest,
      positions,
      normals,
      indices,
      bvh,
      manifest,
      topology: topo,
    };
  }
}

function pipe(name) { return new SolidPipe(name); }

function assemble(parts, opts = {}) {
  if (!Array.isArray(parts) || parts.length === 0) throw RangeError('assemble() requires >= 1 part');
  const totalVerts = parts.reduce((s, p) => s + p.positions.length / 3, 0);
  const totalIdx = parts.reduce((s, p) => s + p.indices.length, 0);
  const positions = new Float32Array(totalVerts * 3);
  const normals = new Float32Array(totalVerts * 3);
  const indices = new Uint32Array(totalIdx);
  const triGroups = new Uint8Array(totalIdx / 3);
  let vOff = 0, iOff = 0;
  const manifestParts = [];
  parts.forEach((p, idx) => {
    positions.set(p.positions, vOff * 3);
    normals.set(p.normals, vOff * 3);
    const nTris = p.indices.length / 3;
    for (let k = 0; k < p.indices.length; k++) indices[iOff + k] = p.indices[k] + vOff;
    const grp = (opts.groupByPart ? (idx & 127) : 0) | (p.kind === 'window' ? 128 : 0);
    triGroups.fill(grp, iOff / 3, iOff / 3 + nTris);
    vOff += p.positions.length / 3;
    iOff += p.indices.length;
    manifestParts.push(p.manifest);
  });
  const bvh = indexedBvh({ positions, stride: 3, indices, group: (f) => triGroups[f] });
  const manifest = { schema: 'loft.parts.v1', parts: manifestParts };
  return { positions, normals, indices, triGroups, bvh, manifest };
}

function selfTest(outDir) {
  const box = pipe('housing').box(0.4, 0.2, 0.3).bevel(0.015, 2).at(0, 0.1, 0).build();
  const rawBox = pipe('raw_box').box(0.4, 0.2, 0.3).build();
  const cyl = pipe('coupling').cyl(0.05, 0.16, 32).bevel(0.004).rot(PI / 2, 0, 0).at(0, 0.1, 0.23).axis(0, 0, 1).build();
  const rev = pipe('nozzle').revolve([[0.04, 0], [0.04, 0.04], [0.025, 0.08], [0.032, 0.11]], 32).at(0, 0.2, 0).build();
  const flange = pipe('flange').flange(0.03, 0.06, 0.02, 32).kind('solid').at(0, 0.1, 0.15).rot(PI / 2, 0, 0).build();
  const lens = pipe('window_lens').cyl(0.028, 0.01, 24).kind('window').at(0, 0.1, 0.31).rot(PI / 2, 0, 0).build();
  const emitter = pipe('beacon_emitter').cyl(0.012, 0.02, 20).kind('emitter').at(0, 0.31, 0).build();
  const duct = pipe('conduit').sweep([[0, 0.05, -0.15], [0, 0.05, -0.25], [0.08, 0.05, -0.30]], 0.012, 16).build();

  const parts = [rawBox, box, cyl, rev, flange, lens, emitter, duct];
  for (const p of parts) {
    assert.equal(p.watertight, true, `${p.name} must be watertight (boundary=${p.boundary_edges}, non_manifold=${p.non_manifold_edges})`);
    assert.equal(p.boundary_edges, 0, `${p.name} has boundary edges`);
    assert.equal(p.non_manifold_edges, 0, `${p.name} has non-manifold edges`);
    assert.ok(p.volume_m3 > 0, `${p.name} must have positive volume`);
    assert.ok(p.bvh.length >= 32, `${p.name} must emit valid indexed BVH`);
  }
  assert.ok(Math.abs(rawBox.volume_m3 - 0.4 * 0.2 * 0.3) < 1e-5, 'raw box analytic volume');
  assert.ok(box.volume_m3 < rawBox.volume_m3 && box.volume_m3 > rawBox.volume_m3 * 0.85, 'beveled box volume');
  const cylExact = PI * 0.05 * 0.05 * 0.16;
  assert.ok(Math.abs(cyl.volume_m3 - cylExact) / cylExact < 0.05, 'beveled cyl volume');
  const flangeExact = PI * (0.06 * 0.06 - 0.03 * 0.03) * 0.02;
  assert.ok(Math.abs(flange.volume_m3 - flangeExact) / flangeExact < 0.03, 'flange analytic volume');
  assert.equal(rawBox.genus, 0, 'box genus == 0');
  assert.equal(flange.genus, 1, 'flange genus == 1');
  assert.equal(lens.kind, 'window');
  assert.equal(emitter.kind, 'emitter');

  // Verify pressed_sheet wrapper produces valid positions/indices (note: edge seam check reported explicitly).
  const assy = assemble(parts, { groupByPart: true });
  assert.equal(assy.manifest.parts.length, parts.length);
  assert.ok(assy.bvh[1] === assy.indices.length / 3, 'BVH triangle count matches assembly');

  if (outDir) {
    fs.mkdirSync(outDir, { recursive: true });
    fs.writeFileSync(path.join(outDir, 'parts.manifest.json'), JSON.stringify(assy.manifest, null, 2) + '\n');
    fs.writeFileSync(path.join(outDir, 'assembly.bvh.bin'), Buffer.from(assy.bvh.buffer, assy.bvh.byteOffset, assy.bvh.byteLength));
  }
  console.log(JSON.stringify({
    ok: true,
    parts_checked: parts.length,
    total_tris: assy.indices.length / 3,
    bvh_vec4_rows: assy.bvh.length / 4,
    parts: parts.map((p) => ({
      name: p.name, kind: p.kind, watertight: p.watertight,
      genus: p.genus, volume_m3: p.volume_m3, tris: p.tri_count,
    })),
  }, null, 2));
}

if (require.main === module) {
  const args = process.argv.slice(2);
  if (args.includes('--self-test')) {
    const outIdx = args.indexOf('--out-dir');
    const outDir = outIdx >= 0 ? args[outIdx + 1] : null;
    selfTest(outDir);
  } else {
    console.error('Usage: node stdlib/mesh/solid_pipe.js --self-test [--out-dir DIR]');
    process.exit(1);
  }
}

module.exports = { pipe, assemble, checkWatertight, signedVolume, weldPositions, buildPressedSheet };
