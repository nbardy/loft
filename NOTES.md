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

The analytic solve reached the checker, which rejected the interval branch in
the quaternion normalization inside the ray query (E701). No image was
produced. The rest-space support solve measured 7.142, 3.148, 2.091 and 3.584 mm
above zero for the four end groups before correction.

## 2026-12-04 05:06 UTC · Direction 2 · Solve once per pose

**Hypothesis / direction.** Write each rigid transform in a Loft motion law,
then reconstruct the bind-space point from the orthonormal axes in the trace.
This keeps the existing Basalt field and bounds contract intact, moves IK out
of the per-ray path, and makes the posed rows available to the prebuilt clip
command. Expect each render frame to pose at exactly five 120 Hz motion ticks
per 24 Hz frame. The volume and eye transforms must agree at those sample times.

**Alternatives considered.** Duplicating the block geometry in a custom
preview ray marcher would drift from the static Monolith asset and give up
native Vis64, bounds and shadow handling. Weakening the field interval contract
would make the result unsuitable for the later render schedule.

**Observed result.** Pending render.

The 240 Hz reference showed comfortable arm reach but rejected the original
hind-leg bind. The outer support box of the kneecap reached 252 mm below
the floor. That deliberately conservative bound is too large to accept before
rendering. The motion-law WGSL also required an explicit unsigned limb index.

## 2026-12-04 05:08 UTC · Direction 3 · Preserve hind clearance

**Hypothesis / direction.** Keep the pelvis higher than the ribcage and shorten
the hind thigh's effective leverage at the hip. Bring the heel's placement
forward enough to keep the original deep knee slabs above the floor through
late stance. Check all three rotated box axes before committing a candidate.
The shoulders should retain their arm motion and roughly 200 mm of reach
reserve. Require positive clearance even for the unchamfered box enclosing each
articulated hind block.

**Alternatives considered.** Raising the whole body would lighten the front
contact, and clipping shin slabs against the floor would hide a failed rig.
Shrinking those slabs would alter the model used by later material studies.

**Observed result.** Pending measurements and render.

The four-frame 512² clay run showed full wrist/ankle articulation and a readable
left-first swing. The shadows separated the aloft knuckles from the planted
right fist. The raised pelvis kept the compressed shins out of the floor.
The CPU envelope measured ≥30.6 mm for every animated hind upper slab and
≥72.0 mm for both shins, with ≥38.0 mm of IK reserve at the hind sockets.
The near shoulder cropped at the start. In the low view, the feet read as rigid
slabs and the light clay merges with the tone of the floor. Grade 6/10 against
a finished character playblast. Shared Metal p95 was 19.63 ms across four
frames, including motion evaluation. This is a small capture under contention.

## 2026-12-04 05:10 UTC · Direction 4 · Show the load transfer

**Hypothesis / direction.** Widen the horizontal framing and move the camera
slightly toward profile so the back foot and planted knuckles remain visible.
Give the wrists and ankles a small pitch confined to swing. It vanishes with
the same quartic envelope as lift, preserving each pin at either transition.
Bound the vertical loss by the whole end group's radius times the swing
angle, leaving clearance throughout swing. Darken the clay values and ground
so the key picks out the head and leading shoulder. Expect all 58 sampled
frames to retain a full silhouette and both diagonal phases to read on the strip.

**Alternatives considered.** An orbit would introduce a second motion in the
floor registration check. Adding noisy surface or lava would compete with
the contacts and belongs to the material/FX studies.

**Observed result.** Pending render.

The four wide samples at 0.0, 0.8, 1.6 and 2.4 s held the complete silhouette.
The far fist separates from its contact shadow at 0.8 s, and the profileward
view gives the rear stride a clearer outline. The face stays readable while
moving across frame, though its 96³ swept field is softer than the slabs.
Grade 7/10 as a clay playblast. The independent 240 Hz audit measured
0.099–0.109 mm stance gaps, numerical-zero pin drift, two or more planted sites,
and 30.64 mm minimum non-contact block envelope clearance. The continuous
swing bound leaves at least 27.1 mm of vertical clearance per unit of lift
envelope. The 832×512 four-frame capture measured 32.66 ms GPU p95 on shared
Metal. This is not an exclusive throughput benchmark.
