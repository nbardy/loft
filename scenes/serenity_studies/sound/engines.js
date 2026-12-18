// The firefly engines. One line each: name, handler file, what it is.
// The page lists them in this order, original first.
const TABLE = [
  ['original',       'original',       'As shipped: a 30 ms gas-cavity chirp per flash and two ringing quartz modes per strike'],
  ['quartz',         'quartz',         'The quartz vessel as a cylindrical shell: strikes ring 22 split mode pairs into a beating shimmer'],
  ['crackle',        'crackle',        'Thermal fracture: each flash spalls its ember with power-law crack energies and Omori aftershocks'],
  ['thermoacoustic', 'thermoacoustic', 'The hot gas cavity sings: synchronized heat release pumps its modes (Rayleigh), pitch follows temperature'],
  ['spark',          'spark',          'Spark discharges: one N-wave per flash with image-source echoes in the glass and a short bottle tail'],
  ['flamelet',       'flamelet',       'Burning pockets: coherent dq/dt whump when the swarm fires together, incoherent flame roar from each'],
]

const ENGINES = new Map(TABLE.map(([name, file, line]) => [name, {name, file: `./engines/${file}.js`, line}]))

// Thin dispatcher. An unknown name is an error, never a fallback.
function chamber(name, scene, L, R) {
  const engine = ENGINES.get(name)
  if (!engine) throw Error(`Unknown firefly engine "${name}". Known: ${[...ENGINES.keys()].join(', ')}`)
  require(engine.file)(scene, L, R)
}

module.exports = {TABLE, ENGINES, chamber}
