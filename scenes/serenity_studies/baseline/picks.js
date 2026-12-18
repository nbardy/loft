// The baseline's picks: one row per study, each naming a variant in that study's own vocabulary.
// To change what the film is, change a `pick` here (or pass `--pick row=name` to render.cjs for one run).
// `original` is what `--original` sets the row to: that study's own "unchanged film" variant. Every name is
// checked against the study's table when render.cjs starts; an unknown one is an error.
//   status  settled = the owner has accepted it; provisional = a study on that thing is still moving.
// glow and signal are names of choices in ../lab/settings.js (CHOICES 'flash' and 'signal'), or of its RECIPES once the
// lab has them; see README.md.
module.exports=[
  {row:'spread', study:'embers', pick:'rim', original:'original', status:'settled',
   line:'Where the flies sit (embers SPREAD): crowding the glass, a sparse axis.'},
  {row:'timing', study:'embers', pick:'original', original:'original', status:'settled',
   line:'Firefly timing: the film\'s own ("we didn\'t really beat original, it\'s still nice").'},
  {row:'glow', study:'lab', pick:'snap with a tail', original:'1.0 (film)', status:'provisional',
   line:'Glow curve of a flash (lab preset): on in 20 ms, about 12% by 0.15 s, 1% by about 1.5 s.'},
  {row:'signal', study:'lab', pick:'film', original:'film', status:'settled',
   line:'Signal settings: the film\'s (instant nudge, radial wave).'},
  {row:'look', study:'embers', pick:'smolder-comet', original:'dot', status:'provisional',
   line:'Ember look (embers look variant): the smolder round\'s comet.'},
  {row:'camera', study:'camera', pick:'original', original:'original', status:'settled',
   line:'Opening camera: the film\'s own (the owner still likes the original opening).'},
  {row:'jet', study:'jet', pick:'final', original:'original', status:'settled',
   line:'Launch exhaust (12.96 to 15 s): the jet study\'s final variant.'},
  {row:'planet', study:'planet', pick:'moonlit-clean', original:'original', status:'settled',
   line:'Planet: moonlit with the clean bent-lattice snow and cloud.'},
  {row:'sky', study:'stars', pick:'starlight-rich', original:'original', status:'provisional',
   line:'End sky (14.5 to 18 s): starlight-rich. The owner finds all current skies too simple; a rework will follow.'},
  {row:'drive', study:'embers', pick:'rejoin', original:'free', status:'settled',
   line:'Swarm drive (pressure, light, hinge) pinned to the original film\'s recorded trace from the camera\'s rejoin time (4.5 s on the film\'s own camera), ramp 1 s, so the launch is unchanged. `free` = never pinned; a number = pin at that second.'},
]
