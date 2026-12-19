// Named cockpit cameras chosen from the clay blocking sheet (shots.js `blocking`),
// recallable in any camera key as {cam:'Cockpit-A'}. Hull coordinates; `lens` is
// frame height over distance at the target. Glass: the fraction of the frame that
// sees sky through the canopy on today's cabin (cabin-view.cjs).
const cameras={
  // Behind the starboard seat on its aisle side, low, near: the window across the top (glass 50%).
  'Cockpit-A':{eye:[.025,.48,1.84],target:[.0075,.47,2.1],lens:.75},
  // The same side, further back: the overhead panel hangs into the top, toys and console mid (33%).
  'Cockpit-B':{eye:[.025,.48,1.78],target:[.0075,.47,2.1],lens:.75},
  // Behind the port seat, further back, the mirror of B (31%).
  'Cockpit-C':{eye:[-.025,.48,1.78],target:[-.0075,.47,2.1],lens:.75},
  // A with a longer lens: the console and toys larger under the window (39%).
  'Cockpit-D':{eye:[.025,.48,1.84],target:[.0075,.47,2.1],lens:1},
}
if(typeof module!=='undefined')module.exports=cameras
