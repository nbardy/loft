// Variant 0: the chamber as shipped at b01fb0fa. A 30 ms gas-cavity chirp per
// brightness crossing and two quartz modes (834 and 2174 Hz x 0.83-1.17)
// per first contact tick. The code lives in film.js so the exact film path
// and this stem share one copy.
const {originalFlashes, originalStrikes} = require('../film.js')

module.exports = function original(scene, L, R) {
  originalFlashes(scene, L, R)
  originalStrikes(scene, L, R)
}
