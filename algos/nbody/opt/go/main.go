// nbody, opt table (SPEC.md §5.4): a copy of the single program (go-single), as §5.4 allows when no
// family gains 3 %; the trials and their measurements are in JOURNAL.md. Each step needs the one
// before and has only ten pairs, too little to share between goroutines (family 1); the bodies are
// already structs in an array, and a structure of arrays was within the noise in Go (family 3); Go
// can only forbid inlining (family 4) and has no aliasing annotation (family 5).
//
// As in the single: five bodies (the Sun, Jupiter, Saturn, Uranus, Neptune), each a struct of seven
// float64 in an array. The Sun gets the opposite of the total momentum, then n steps of 0.01: the
// pair loop i < j with one square root per pair updates the velocities, then every position moves.
// The energy is printed with 9 decimals before and after. Every sum and product is grouped as in
// the annex, and every product that feeds a sum is converted with float64(), which forbids Go to
// fuse them into a multiply-add (SPEC.md §4.7).
package main

import (
	"fmt"
	"math"
	"os"
	"strconv"
)

const (
	PI            = 3.141592653589793
	SOLAR_MASS    = 4 * PI * PI
	DAYS_PER_YEAR = 365.24
)

type Body struct{ x, y, z, vx, vy, vz, mass float64 }

func planet(x, y, z, vx, vy, vz, mass float64) Body {
	return Body{x, y, z, vx * DAYS_PER_YEAR, vy * DAYS_PER_YEAR, vz * DAYS_PER_YEAR, mass * SOLAR_MASS}
}

func advance(bodies *[5]Body, dt float64) {
	for i := 0; i < 5; i++ {
		for j := i + 1; j < 5; j++ {
			dx := bodies[i].x - bodies[j].x
			dy := bodies[i].y - bodies[j].y
			dz := bodies[i].z - bodies[j].z
			d2 := (float64(dx*dx) + float64(dy*dy)) + float64(dz*dz)
			mag := dt / (d2 * math.Sqrt(d2))
			mi, mj := bodies[i].mass, bodies[j].mass
			bodies[i].vx -= float64((dx * mj) * mag)
			bodies[i].vy -= float64((dy * mj) * mag)
			bodies[i].vz -= float64((dz * mj) * mag)
			bodies[j].vx += float64((dx * mi) * mag)
			bodies[j].vy += float64((dy * mi) * mag)
			bodies[j].vz += float64((dz * mi) * mag)
		}
	}
	for i := range bodies {
		b := &bodies[i]
		b.x += float64(dt * b.vx)
		b.y += float64(dt * b.vy)
		b.z += float64(dt * b.vz)
	}
}

func energy(bodies *[5]Body) float64 {
	e := 0.0
	for i := range bodies {
		b := &bodies[i]
		e += float64((0.5 * b.mass) * ((float64(b.vx*b.vx) + float64(b.vy*b.vy)) + float64(b.vz*b.vz)))
		for j := i + 1; j < 5; j++ {
			dx := b.x - bodies[j].x
			dy := b.y - bodies[j].y
			dz := b.z - bodies[j].z
			e -= (b.mass * bodies[j].mass) / math.Sqrt((float64(dx*dx)+float64(dy*dy))+float64(dz*dz))
		}
	}
	return e
}

func main() {
	n := 1000
	if len(os.Args) > 1 {
		var err error
		if n, err = strconv.Atoi(os.Args[1]); err != nil {
			panic(err)
		}
	}
	bodies := [5]Body{
		{0, 0, 0, 0, 0, 0, SOLAR_MASS},
		planet(4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01, 1.66007664274403694e-03, 7.69901118419740425e-03, -6.90460016972063023e-05, 9.54791938424326609e-04),
		planet(8.34336671824457987e+00, 4.12479856412430479e+00, -4.03523417114321381e-01, -2.76742510726862411e-03, 4.99852801234917238e-03, 2.30417297573763929e-05, 2.85885980666130812e-04),
		planet(1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01, 2.96460137564761618e-03, 2.37847173959480950e-03, -2.96589568540237556e-05, 4.36624404335156298e-05),
		planet(1.53796971148509165e+01, -2.59193146099879641e+01, 1.79258772950371181e-01, 2.68067772490389322e-03, 1.62824170038242295e-03, -9.51592254519715870e-05, 5.15138902046611451e-05),
	}
	px, py, pz := 0.0, 0.0, 0.0
	for i := range bodies {
		px += float64(bodies[i].vx * bodies[i].mass)
		py += float64(bodies[i].vy * bodies[i].mass)
		pz += float64(bodies[i].vz * bodies[i].mass)
	}
	bodies[0].vx = -px / SOLAR_MASS
	bodies[0].vy = -py / SOLAR_MASS
	bodies[0].vz = -pz / SOLAR_MASS
	fmt.Printf("%.9f\n", energy(&bodies))
	for i := 0; i < n; i++ {
		advance(&bodies, 0.01)
	}
	fmt.Printf("%.9f\n", energy(&bodies))
}
