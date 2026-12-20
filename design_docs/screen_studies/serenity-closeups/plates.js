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
    Keeper: 'Catch, cotter pin and twin rivet lines',
    Filler: 'Locking cap in the aft service plate',
    Rail: 'Copper feed at the lower return',
    Guard: 'Reinforcement at the rear of the cockpit',
    Saddle: 'Bridge over the cargo shell',
    Seam: 'Pressed seam beside the inspection light',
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
// Keep the original lenses for the release comparison. The final group
// adds detail studies that did not have matching camera plates before.
const matched = ['Neck','Cover','Head','Shoulder','Fin','Flight','Rivets','Glass','Ring','Cowl','Rake','Latch','Hinge']
const studies = [...matched,'Blinds','Ridge','Scoop','Vane','Elbow','Seam','Keeper','Filler','Saddle','Rail','Guard']
// These lenses also have native 3840 × 1664 prints. Keep the same
// 2400 × 1040 samples on both sides of all comparison wipes.
const prints = ['Neck','Seam','Flight','Rivets']
if (typeof module !== 'undefined') module.exports = {plates,studies,matched,prints}
