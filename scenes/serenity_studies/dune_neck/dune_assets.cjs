// Offline asset baker for the forked Dune Monolithic Neck mesh.
// Wraps dune_mesh.js + dune_airframe.js (keeping all other fittings identical to
// scenes/orbital_burn/) and pads Vertices/Corners to the exact stock draw
// boundaries (HULL_VERTICES=467374, GEAR_START=1890876, GLASS_START=1906140) so
// stock and Dune meshes share the exact same cinema.loft schedule & shaders.
// The BVH (Tree) is built strictly on real non-degenerate triangles for peak speed.
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const { createHash } = require('node:crypto')

const HERE = __dirname
const ORB = path.resolve(HERE, '../../orbital_burn')
const STDLIB = path.resolve(HERE, '../../../stdlib')
const { fittings } = require(path.join(ORB, 'orbit.cjs'))
const gearMod = require(path.join(ORB, 'gear.js'))
const stripVis = require(path.join(STDLIB, 'lighting/strip_visibility.js'))
const indexedBvh = require(path.join(STDLIB, 'mesh/indexed_bvh.js'))
const stockAssets = require(path.join(ORB, 'fitted-assets.cjs'))

const HULL_VERTICES = 467374
const GEAR_START = 1890876
const GEAR_INDICES = 15264
const GLASS_START = GEAR_START + GEAR_INDICES // 1906140
const TOTAL_CORNERS = 1923708

const OUT = process.env.DUNE_NECK_OUT || path.join(os.homedir(), 'git/loft/out/serenity-studies/dune-neck')
const CACHE_DIR = path.join(OUT, '.cache', 'dune-mesh')

const sha = b => createHash('sha256').update(b).digest('hex')

function loadFittings() {
  return fittings.map(k => {
    if (k === 'airframe') return require(path.join(HERE, 'dune_airframe.js'))
    return require(path.join(ORB, k + '.js'))
  })
}

function buildDuneMesh() {
  const charts = []
  const mesh = require(path.join(HERE, 'dune_mesh.js'))(charts, ...loadFittings())
  const { vertex: v, faces, ranges } = mesh

  // Extract the 8 planar service lamps (code === 164) in exact bay*2+side order.
  const fixtures = []
  for (let i = 0; i < v.length; i += 11) if (v[i + 9] === 164) {
    const a = v.slice(i, i + 3)
    const axis = k => a.map((x, j) => (v[i + k + j] - x) * 0.5)
    const u = axis(11), b = axis(22)
    const center = a.map((x, k) => x + u[k] + b[k])
    const side = Number(center[0] > 0)
    const bay = Math.abs(center[0]) > 0.9 ? 3 : center[2] < 0.5 ? 0 : center[2] < 1.5 ? 1 : 2
    const row = bay * 2 + side
    if (fixtures[row] || v[i + 42] !== 164 || a.some((x, k) => Math.abs(x + v[i + 33 + k] - 2 * center[k]) > 1e-7)) {
      throw Error(`Expected one planar lamp per side in bay ${bay} (side ${side})`)
    }
    fixtures[row] = [...center, v[i + 6] / 255, ...u, v[i + 7] / 255, ...b, v[i + 8] / 255]
    i += 33
  }
  const header = new Float32Array(fixtures.flat())
  if (header.length !== 96 || !header.every(Number.isFinite)) {
    throw Error(`Expected 8 service lamps (96 floats), got ${header.length}`)
  }

  const rigid = faces.findIndex(i => i >= ranges[0].end)
  if (rigid <= 0 || rigid % 3) throw Error('Expected a separate rigid hull')
  const shadows = stripVis(
    { positions: v, stride: 11, indices: faces.slice(0, rigid) },
    fixtures.map(a => ({ center: a.slice(0, 3), u: a.slice(4, 7), v: a.slice(8, 11) }))
  )
  const Lamps = new Uint16Array(header.byteLength / 2 + shadows.length)
  new Float32Array(Lamps.buffer, 0, header.length).set(header)
  Lamps.set(shadows, header.byteLength / 2)
  if (Lamps.byteLength !== 131096 * 16) throw Error(`Unexpected Lamps size ${Lamps.byteLength}`)

  const glass = faces.findIndex(i => i >= ranges.at(-1).start)
  const glassCount = faces.length - glass
  const count = v.length / 11
  const gear = gearMod(0)
  if (count > HULL_VERTICES) {
    throw Error(`Dune mesh vertex count (${count}) exceeds HULL_VERTICES (${HULL_VERTICES})`)
  }
  if (glass > GEAR_START) {
    throw Error(`Dune mesh opaque indices (${glass}) exceed GEAR_START (${GEAR_START})`)
  }
  if (glassCount !== TOTAL_CORNERS - GLASS_START) {
    throw Error(`Expected ${TOTAL_CORNERS - GLASS_START} glass indices, got ${glassCount}`)
  }
  if (gear.faces.length !== GEAR_INDICES || gear.vertex.length !== 11184 * 11) {
    throw Error('Unexpected gear geometry')
  }
  if (charts.length !== count * 2) throw Error('Charts length mismatch')

  const Vertices = new Float32Array(16 * HULL_VERTICES)
  for (const r of ranges) for (let i = r.start; i < r.end; i++) {
    const j = 11 * i
    Vertices.set([
      v[j], v[j + 1], v[j + 2], v[j + 9],
      v[j + 3], v[j + 4], v[j + 5], v[j + 10],
      v[j + 6] / 255, v[j + 7] / 255, v[j + 8] / 255, r.hinge ? r.c : 0,
      charts[2 * i], charts[2 * i + 1], r.hinge ? r.s : 0, +r.hinge,
    ], i * 16)
  }
  if (!Vertices.every(Number.isFinite)) throw Error('Non-finite vertex in Dune mesh')

  // Corners padded so GEAR_START and GLASS_START match stock cinema.loft draw ranges.
  const Corners = new Uint32Array(TOTAL_CORNERS)
  Corners.set(faces.slice(0, glass), 0)
  // [glass .. GEAR_START] stay 0 (degenerate (0,0,0) tris ignored by rasterizer)
  for (let i = 0; i < gear.faces.length; i++) Corners[GEAR_START + i] = gear.faces[i] + HULL_VERTICES
  Corners.set(faces.slice(glass), GLASS_START)

  // Compact real-triangle index array for BVH (zero degenerate triangles in Tree!).
  const RealCorners = new Uint32Array(glass + gear.faces.length + glassCount)
  RealCorners.set(faces.slice(0, glass), 0)
  for (let i = 0; i < gear.faces.length; i++) RealCorners[glass + i] = gear.faces[i] + HULL_VERTICES
  RealCorners.set(faces.slice(glass), glass + gear.faces.length)

  return {
    Vertices,
    Corners,
    RealCorners,
    Lamps,
    stats: {
      realVertices: count,
      stockVertices: HULL_VERTICES,
      verticesDelta: count - HULL_VERTICES,
      realOpaqueTriangles: glass / 3,
      stockOpaqueTriangles: GEAR_START / 3,
      trianglesDelta: (glass - GEAR_START) / 3,
      glassTriangles: glassCount / 3,
      gearTriangles: gear.faces.length / 3,
    },
  }
}

function buildDuneTree(vertices, realCorners, gear) {
  const positions = new Float32Array(vertices.length + gear.length)
  positions.set(vertices)
  positions.set(gear, vertices.length)
  const group = i => {
    const k = realCorners[i * 3] * 16
    if (k >= vertices.length) return 9
    if (vertices[k + 15] !== 0) {
      const turn = Math.atan2(vertices[k + 14], vertices[k + 11])
      return 1 + (Math.floor(turn * 4 / Math.PI) & 7)
    }
    return vertices[k + 7] === 1 || vertices[k + 3] === 146 ? 128 : 0
  }
  const tree = indexedBvh({ positions, stride: 16, indices: realCorners, group })
  if (tree.length > 2900000 * 4) throw Error('Dune Tree exceeds posed_mesh capacity (2900000)')
  return tree
}

function sourceSignature() {
  const files = [
    path.join(HERE, 'dune_assets.cjs'),
    path.join(HERE, 'dune_mesh.js'),
    path.join(HERE, 'dune_airframe.js'),
    path.join(ORB, 'gear.js'),
    path.join(ORB, 'orbit.cjs'),
    path.join(STDLIB, 'mesh/pressed_sheet.js'),
    path.join(STDLIB, 'mesh/indexed_bvh.js'),
    path.join(STDLIB, 'lighting/strip_visibility.js'),
    ...fittings.filter(k => k !== 'airframe').map(k => path.join(ORB, k + '.js')),
  ]
  return sha(files.map(f => sha(fs.readFileSync(f))).join(''))
}

function prepareDune() {
  // Ensure stock Stock.bin & Chamber.bin exist too.
  const stockMeta = stockAssets.prepare()
  const stockDir = path.resolve(stockAssets.dir)

  fs.mkdirSync(CACHE_DIR, { recursive: true })
  const record = path.join(CACHE_DIR, 'dune_assets.json')
  const source = sourceSignature()
  if (fs.existsSync(record)) {
    const cache = JSON.parse(fs.readFileSync(record, 'utf8'))
    if (cache.source === source && ['Vertices', 'Corners', 'RealCorners', 'Lamps'].every(k => {
      const f = path.join(CACHE_DIR, `${k}.bin`)
      return fs.existsSync(f) && sha(fs.readFileSync(f)) === cache.hashes[k]
    })) {
      return {
        ...cache,
        dir: CACHE_DIR,
        tables: {
          Vertices: path.join(CACHE_DIR, 'Vertices.bin'),
          Corners: path.join(CACHE_DIR, 'Corners.bin'),
          Lamps: path.join(CACHE_DIR, 'Lamps.bin'),
          Stock: path.join(stockDir, 'Stock.bin'),
          Chamber: path.join(stockDir, 'Chamber.bin'),
        },
        stockHashes: stockMeta.hashes,
      }
    }
  }

  console.log('Baking Dune monolithic neck mesh tables...')
  const t0 = Date.now()
  const built = buildDuneMesh()
  const hashes = {}
  for (const k of ['Vertices', 'Corners', 'RealCorners', 'Lamps']) {
    const buf = Buffer.from(built[k].buffer, built[k].byteOffset, built[k].byteLength)
    hashes[k] = sha(buf)
    fs.writeFileSync(path.join(CACHE_DIR, `${k}.bin`), buf)
  }
  const meta = { source, hashes, stats: built.stats }
  fs.writeFileSync(record, JSON.stringify(meta, null, 2) + '\n')
  console.log(
    `Baked Dune mesh in ${((Date.now() - t0) / 1000).toFixed(1)}s: ` +
    `${built.stats.realVertices} verts (${built.stats.verticesDelta} vs stock), ` +
    `${built.stats.realOpaqueTriangles} opaque tris (${built.stats.trianglesDelta} vs stock).`
  )
  return {
    ...meta,
    dir: CACHE_DIR,
    tables: {
      Vertices: path.join(CACHE_DIR, 'Vertices.bin'),
      Corners: path.join(CACHE_DIR, 'Corners.bin'),
      Lamps: path.join(CACHE_DIR, 'Lamps.bin'),
      Stock: path.join(stockDir, 'Stock.bin'),
      Chamber: path.join(stockDir, 'Chamber.bin'),
    },
    stockHashes: stockMeta.hashes,
  }
}

function duneTreeFile(duneMeta, gear) {
  const key = sha(duneMeta.hashes.Vertices + duneMeta.hashes.RealCorners + sha(Buffer.from(gear.buffer, gear.byteOffset, gear.byteLength)))
  const out = path.join(CACHE_DIR, `Tree_${key.slice(0, 24)}.bin`)
  if (fs.existsSync(out)) return out
  const load = (name, ArrayType) => {
    const b = fs.readFileSync(path.join(CACHE_DIR, `${name}.bin`))
    return new ArrayType(b.buffer, b.byteOffset, b.byteLength / 4)
  }
  const t0 = Date.now()
  const tree = buildDuneTree(load('Vertices', Float32Array), load('RealCorners', Uint32Array), gear)
  fs.writeFileSync(out, Buffer.from(tree.buffer, tree.byteOffset, tree.byteLength))
  console.log(`Built Dune BVH (${tree.length / 4} rows) in ${((Date.now() - t0) / 1000).toFixed(1)}s`)
  return out
}

module.exports = { prepareDune, duneTreeFile, CACHE_DIR }
if (require.main === module) {
  const meta = prepareDune()
  console.log(JSON.stringify(meta.stats, null, 2))
}
