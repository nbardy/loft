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
  {row:'glow', study:'lab', pick:'owner-snap', original:'1.0 (film)', status:'settled',
   line:'Owner-tuned flash curve (5 ms peak, 20 ms half, 47 ms to 10%, 155 ms to 1%) with one-flash behaviour.'},
  {row:'signal', study:'lab', pick:'film', original:'film', status:'settled',
   line:'Signal settings: the film\'s (instant nudge, radial wave).'},
  {row:'look', study:'embers', pick:'fizzle', original:'dot', status:'settled',
   line:'Ember look (embers look variant): one-flash red-hot burn with patchy ember sputter and early sparks (look 18).'},
  {row:'camera', study:'camera', pick:'original', original:'original', status:'settled',
   line:'Opening camera: the film\'s own (the owner still likes the original opening).'},
  {row:'jet', study:'jet', pick:'final-tamed', original:'original', status:'settled',
   line:'Launch exhaust (12.96 to 15 s): final with near-camera distance attenuation (z < 10.5 hull) to tame the 14 s lens-close X-flare.'},
  {row:'planet', study:'planet', pick:'moonlit-clean', original:'original', status:'settled',
   line:'Planet: moonlit with the clean bent-lattice snow and cloud.'},
  {row:'sky', study:'stars', pick:'starlight-v3', original:'original', status:'provisional',
   line:'End sky (14.5 to 18 s): starlight-v3, richer granulated Milky Way star clouds with crisp dust-lane cuts and a 4-tier perceptual star-size hierarchy.'},
  {row:'drive', study:'embers', pick:'rejoin', original:'free', status:'settled',
   line:'Swarm drive (pressure, light, hinge) pinned to the original film\'s recorded trace from the camera\'s rejoin time (4.5 s on the film\'s own camera), ramp 1 s, so the launch is unchanged. `free` = never pinned; a number = pin at that second.'},
]
