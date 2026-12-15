// Camera names are also the live view query and the gallery's deep links.
const plates = {
  'Drive': {
    Rivets: 'Steel heads on the raised cheek',
    Studs: 'A single row of upset heads',
    Collar: 'The joint between the two castings',
    Lines: 'Copper sleeves and a shared saddle',
    Ring: 'The main engine coupling',
    Clamps: 'Across the crown of the ring',
    Manifold: 'Between the tension lugs',
    Nozzle: 'Flutes at the throat of the torch'
  },
  'Nacelles': {
    Band: 'The starboard engine band',
    Cowl: 'Over the intake fairing',
    Intake: 'The fan behind the rolled lip',
    Turbine: 'Looking along the exhaust petals',
    Shields: 'Cover strips and paired pins',
    Wing: 'Lines across the wing root'
  },
  'Hull': {
    Registry: 'The illuminated nameplate',
    Radiator: 'Along the dorsal covers',
    Hatch: 'The raised service hatch',
    Cells: 'Across the port flank',
    Shuttle: 'A closer look at the port fittings',
    Socket: 'Under the belly'
  },
  'Bridge': {
    Bridge: 'The flight deck from outside',
    Canopy: 'Looking down through the glass',
    Deck: 'Forward between the seats',
    Aisle: 'Back toward the pressure door',
    Console: 'The wraparound switch bank',
    Panel: 'Both stations under the windscreen'
  },
  'Instruments': {
    Pilot: 'Over the pilot’s yoke',
    Scope: 'The opposite station',
    Gauges: 'Needles and pivots',
    Wash: 'Dinosaurs on the dashboard',
    Rex: 'Painted eye and two rows of teeth'
  },
  'Hangar': {
    Hangar: 'At rest under the bay lights',
    Gear: 'The landing gear at full extension',
    Retracted: 'The same housing with the gear stowed',
    Strut: 'Torque links and the port landing shoe'
  },
  'Orbit': {
    Flight: 'The orbital bank at frame 492',
    Approach: 'Above the night side',
    Overhead: 'The plan of the wings',
    Dorsal: 'Forward over the spine',
    Keel: 'Looking up from below',
    Aft: 'From the starboard quarter',
    Glass: 'The pressure vessel under the petals'
  }
}
if (typeof module !== 'undefined') module.exports = plates
