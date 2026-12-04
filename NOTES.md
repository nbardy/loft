# Study 02 · Gorilla knuckle gait

## 2026-12-04 04:59 UTC · Direction 1 · Pins before pose

**Hypothesis / direction.** Start from the 65 authored Basalt rows and the head
field. A world-space pin drives each wrist or ankle, and its parent's socket and
a fixed-length two-bone solve drive the rest of the limb. The pelvis carries the
legs and counter-rotates under the ribcage, which carries the arms and neck.
Keep the skull and both embers on one transform. The rigid end groups keep
their bind orientation against the floor in this first pass.

Advance 2.64 m in two 1.20 s cycles along +Z. Each 1.32 m stride has 68% stance
(0.816 s) and 32% swing (0.384 s). Offset each hand by half a cycle, and lead
each hand's lift with the opposite hind foot by 0.12 cycles. The prediction is
at least two supports throughout, with a 0.20-cycle diagonal overlap and
zero world-space motion from a planted contact. Predict peak swing clearance
of 0.20 m at the knuckles and 0.16 m at the back feet. The body drops roughly
0.17 m from the bind to retain elbow bend at full reach. Predict over 20 mm
of reach reserve at every socket. Solve floor offsets against the actual slab
SDF, including the hooked thumb and the round on each toe, with a 0.10 mm
target gap. Audit all blocks at 240 Hz in addition to checking the poses on
screen. The target is <=50 ms GPU p95 at 512² on the prebuilt Metal path.

**Alternatives considered.** Driving the joints in FK would leave contact drift
to be corrected after the fact. The stock reactive walker has a live support
scheduler, useful when speed and turn are inputs. This shot has a known
distance, beat and flat floor, so absolute-time pins let any frame render
independently and leave the exact phase available to later study engines.
A single translated body or camera-relative treadmill would obscure the
difference between lifted and planted limbs.

**Clay brief.** The lowered brow between the high shoulders is the focal point.
A warm, broad upper key defines the big basalt facets and puts a shadow under
each planted fist. Use cool skylight in the far limbs and warm floor return
under the chest. Group the image into a dark torso underside, midtone ground
and sky, and bright face and upper planes. Keep the ground and background
quiet, with sparse transverse scale marks for reading the fixed world contact.
Neutral charcoal and warm stone dominate. Amber is reserved for the eyes.
Frame from low three-quarter, with a separate level profile for the contacts.

**Observed result.** Pending render.
