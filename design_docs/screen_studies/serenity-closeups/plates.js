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
  'Neck': {
    Neck: 'Port side of the yoke',
    Rake: 'The same view with the sun across the lids',
    Cover: 'Replacement panels and pressed ribs',
    Latch: 'Seat, lever and hinge',
    Hinge: 'Looking back towards the bulkhead light',
    Vent: 'Folded lips over the plenum',
    Spine: 'The dorsal conduit and access doors'
  },
  'Nacelles': {
    Band: 'The starboard engine band',
    Cowl: 'Over the intake fairing',
    Scoop: 'Copper hinge under the scoop light',
    Intake: 'The fan behind the rolled lip',
    Turbine: 'Looking along the exhaust petals',
    Shields: 'Cover strips and paired pins',
    Wing: 'Lines across the wing root'
  },
  'Hull': {
    Head: 'The nose and pressure joint',
    Quarter: 'A three-quarter view across the bow',
    Brow: 'From the side of the windscreen',
    Blinds: 'Quarter lights under the visor',
    Apron: 'A service hatch below the windscreen',
    Landing: 'Reflectors in the twin landing lamps',
    Shoulder: 'The radiator housing above the collectors',
    Ridge: 'Fasteners on the shoulder plate',
    Truss: 'The port engine mount',
    Fin: 'Along the moving fin',
    Tip: 'The red repair panel in flight',
    Vane: 'The folded lips of the cooling vents',
    Elbow: 'A copper bend at the root of the fin',
    Returns: 'Twin coolant lines above the glass',
    Bank: 'The inner rail against the engine glass',
    Tail: 'Heat shields around the drive',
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
// The first ten lenses also have matched renders of the previous build.
const matched = ['Neck','Cover','Head','Shoulder','Fin','Flight','Rivets','Glass','Ring','Cowl']
const studies = [...matched,'Hinge','Blinds','Ridge','Scoop','Vane','Elbow']
if (typeof module !== 'undefined') module.exports = {plates,studies}
