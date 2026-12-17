// The jet study's variants. Each row names a gas handler in jets.wgsl (the main
// launch exhaust, 12.96-15 s) and a plume handler in plumes.wgsl (the two side
// jets, 8.2-12.65 s), and says in one line what it changes.
const variants=[
  {name:'original', gas:'gasOriginal', plume:'plumeOriginal',
   line:'The film as shipped (commit b01fb0fa).'},
  {name:'warp', gas:'gasWarp', plume:'plumeOriginal',
   line:'The owner\'s idea alone: two levels of curl-noise domain warp that grow with the gas\'s age; width and colour unchanged.'},
  {name:'selfsim', gas:'gasSelfsim', plume:'plumeOriginal',
   line:'Eddy size follows the local radius, and the radius grows with the gas\'s age: fine near the ship, big and cooler by the camera.'},
  {name:'pairing', gas:'gasPairing', plume:'plumeOriginal',
   line:'Discrete shear rollers that pair up (spacing doubles) as they age, with calm and violent stretches.'},
  {name:'throttle', gas:'gasThrottle', plume:'plumeOriginal',
   line:'Uneven engine pulses at emission: bright swelling knots, thin gaps and misfires, carried with the gas.'},
  {name:'billows', gas:'gasBillows', plume:'plumeOriginal',
   line:'The jet breaks up after half a second into separate puffs that cool to ember red and dark soot.'},
  {name:'mix', gas:'gasMix', plume:'plumeScaled',
   line:'Self-similar eddies, one level of age-growing warp, gentle throttle knots, cooling with age and soot in the oldest gas.'},
]
// Not shown on the page: the measurement's gas-free baseline.
const instruments={bare:{gas:'gasNone',plume:'plumeNone',line:'No main jet and no side plumes.'}}
// Variants whose side plumes are filmed at 10.25 s and 9.5-11.5 s.
const plumeShots=['original','mix']
module.exports={variants,instruments,plumeShots}
