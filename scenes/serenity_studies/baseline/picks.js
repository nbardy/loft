// The baseline's picks: one row per study, each naming a variant in that study's own vocabulary.
// To change what the film is, change a `pick` here (or pass `--pick row=name` to render.cjs for one run).
// `original` is what `--original` sets the row to: that study's own "unchanged film" variant. Every name is
// checked against the study's table when render.cjs starts; an unknown one is an error.
//   status  settled = the owner has accepted it; provisional = a study on that thing is still moving.
module.exports=[
  {row:'spread', study:'embers', pick:'even', original:'original', status:'provisional',
   line:'Where the flies sit (embers SPREAD): evenly over the disc. The owner leans to `soft`; compare with `--pick spread=soft`.'},
  {row:'timing', study:'embers', pick:'slow-small', original:'original', status:'provisional',
   line:'Firefly timing: 0.16 Hz clocks, radius .075, slow front (embers timing variant). The owner may prefer the original.'},
  {row:'linger', study:'embers', pick:2.5, original:'timing', status:'provisional',
   line:'Glow decay multiplier (seconds scale of a flash), separate from the timing because a flash-length study is running. `timing` = the timing\'s own.'},
  {row:'look', study:'embers', pick:'comet-a', original:'dot', status:'provisional',
   line:'Ember look (embers look variant): crusted head with a short lit-smoke wake. A smolder round is in progress.'},
  {row:'camera', study:'camera', pick:'orbit', original:'original', status:'provisional',
   line:'Opening camera (0 to ~7.8 s): a steady orbit behind the glass bulb, rejoining the film at 7.8 s. A second round is in progress.'},
  {row:'jet', study:'jet', pick:'kw-full', original:'original', status:'provisional',
   line:'Launch exhaust (12.96 to 15 s): knots and curl warp with the original volume mostly back. A final jet is in progress.'},
  {row:'planet', study:'planet', pick:'alpine', original:'original', status:'settled',
   line:'Planet: soft cloud, charted coasts, the light web and alpine snow (ground, snow, lights settled). Its clouds are being reworked.'},
  {row:'sky', study:'stars', pick:'lanes-bold', original:'original', status:'provisional',
   line:'End sky (14.5 to 18 s): galactic band with dust lanes (bold cut). The owner finds all current skies too simple.'},
  {row:'drive', study:'embers', pick:'rejoin', original:'free', status:'settled',
   line:'Swarm drive (pressure, light, hinge) pinned to the original film\'s recorded trace from the camera\'s rejoin time (4.5 s on the film\'s own camera), ramp 1 s, so the launch is unchanged. `free` = never pinned; a number = pin at that second.'},
]
