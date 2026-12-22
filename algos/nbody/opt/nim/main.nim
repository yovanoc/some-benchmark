# nbody, opt table (SPEC.md §5.4): the single program (nim-single) with its bodies as value types
# (family 3, memory layout, which annex A.9 names for Nim): `object` instead of `ref object`, the
# seven float64 of each body stored in the array itself rather than behind a pointer to the heap.
# A structure of arrays was 5 % slower than this array of objects (JOURNAL.md). Each step needs
# the one before and has only ten pairs, too little to share between threads (family 1).
#
# As in the single: five bodies (the Sun, Jupiter, Saturn, Uranus, Neptune), seven float64 each.
# The Sun gets the opposite of the total momentum, then n steps of 0.01: the pair loop i < j with
# one square root per pair updates the velocities, then every position moves. The energy is
# printed with 9 decimals before and after (formatFloat: snprintf of the C library). Every sum and
# product is grouped as in the annex; nimflags turns off the C compiler's fused multiply-add
# (SPEC.md §4.7).

import std/[math, os, strutils]

const
  SolarMass = 4.0 * PI * PI
  DaysPerYear = 365.24

type Body = object
  x, y, z, vx, vy, vz, mass: float64

proc planet(x, y, z, vx, vy, vz, mass: float64): Body =
  Body(x: x, y: y, z: z, vx: vx * DaysPerYear, vy: vy * DaysPerYear, vz: vz * DaysPerYear,
       mass: mass * SolarMass)

proc advance(bodies: var array[5, Body], dt: float64) =
  for i in 0 ..< 5:
    for j in i + 1 ..< 5:
      let dx = bodies[i].x - bodies[j].x
      let dy = bodies[i].y - bodies[j].y
      let dz = bodies[i].z - bodies[j].z
      let d2 = (dx * dx + dy * dy) + dz * dz
      let mag = dt / (d2 * sqrt(d2))
      let mi = bodies[i].mass
      let mj = bodies[j].mass
      bodies[i].vx -= (dx * mj) * mag
      bodies[i].vy -= (dy * mj) * mag
      bodies[i].vz -= (dz * mj) * mag
      bodies[j].vx += (dx * mi) * mag
      bodies[j].vy += (dy * mi) * mag
      bodies[j].vz += (dz * mi) * mag
  for b in bodies.mitems:
    b.x += dt * b.vx
    b.y += dt * b.vy
    b.z += dt * b.vz

proc energy(bodies: array[5, Body]): float64 =
  for i in 0 ..< 5:
    let b = bodies[i]
    result += (0.5 * b.mass) * ((b.vx * b.vx + b.vy * b.vy) + b.vz * b.vz)
    for j in i + 1 ..< 5:
      let dx = b.x - bodies[j].x
      let dy = b.y - bodies[j].y
      let dz = b.z - bodies[j].z
      result -= (b.mass * bodies[j].mass) / sqrt((dx * dx + dy * dy) + dz * dz)

proc main() =
  let n = if paramCount() > 0: parseInt(paramStr(1)) else: 1000
  var bodies = [
    Body(mass: SolarMass),
    planet(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04),
    planet(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04),
    planet(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05),
    planet(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05),
  ]
  var px, py, pz = 0.0
  for b in bodies:
    px += b.vx * b.mass
    py += b.vy * b.mass
    pz += b.vz * b.mass
  bodies[0].vx = -px / SolarMass
  bodies[0].vy = -py / SolarMass
  bodies[0].vz = -pz / SolarMass
  echo formatFloat(energy(bodies), ffDecimal, 9)
  for i in 0 ..< n:
    advance(bodies, 0.01)
  echo formatFloat(energy(bodies), ffDecimal, 9)

main()
