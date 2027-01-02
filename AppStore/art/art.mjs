// Draws AppStore/art/universal.png from duyet/art-engine: node art.mjs <art-engine dir> <out.png> [scale]
// The picture is one chat: a question, and a reply that holds several doors (the models of one app).
import { writeFileSync } from "node:fs"
import { join, resolve } from "node:path"
const [engine, out, scale = "1"] = process.argv.slice(2)
const load = (f) => import(join(resolve(engine), f))
const { SCENES } = await load("src/scenes.js")
const { leaf } = await load("src/orchard.js")
const { disc } = await load("src/brush.js")
const { bubble, dot, frame, line, shade, slab } = await load("src/things.js")

// Apple's universal creative asset. Everything that must be read stays inside its art safe area.
const W = 5244, H = 2950
const SAFE = { x: 1921, y: 660, w: 1402, h: 962 }

const door = (k, x, y, tall, paint) => {
  const d = frame(x, y, tall)
  const arch = (w, h, top) => [
    ...Array.from({ length: 17 }, (_, j) => {
      const a = Math.PI + (j / 16) * Math.PI
      return [Math.cos(a) * w, top + w + Math.sin(a) * w]
    }),
    [w, h],
    [-w, h],
  ]
  const outline = d(arch(0.34, 0.46, -0.52))
  shade(k, outline, tall * 0.035, tall * 0.05)
  slab(k, outline, "deep", { size: tall * 0.07 })
  slab(k, d(arch(0.27, 0.43, -0.45)), paint, { size: tall * 0.09, dir: Math.PI / 2, vary: 0.2 })
  line(k, d([[-0.4, 0.47], [0.4, 0.47]]), tall * 0.07, "gold")
  k.fill(d(disc(0, -0.17, 0.12)), "deep")
  k.fill(d(disc(0, -0.17, 0.085)), { gold: 2, cream: 2 })
  dot(k, ...d([0.12, 0.14]), tall * 0.05, "deep")
  line(k, d([[0.12, 0.14], [0.12, 0.27]]), tall * 0.045, "deep")
}

const scene = (k) => {
  k.cloth("ground", { size: k.S * 0.03 })
  const u = +scale
  // A point of the safe area, as fractions of it.
  const x = (f) => (SAFE.x + SAFE.w * f) * u
  const y = (f) => (SAFE.y + SAFE.h * f) * u
  const S = SAFE.w * u
  // The question, from the right.
  bubble(k, frame(x(0.68), y(0.15), S), 0.66, 0.24, "gold", { tail: 1, s: S, inside: "lines" })
  // The reply, from the left, with three doors in it.
  bubble(k, frame(x(0.47), y(0.62), S), 1.0, 0.46, "cream", { tail: -1, s: S })
  const doors = ["red", "sky", "leaf"]
  doors.forEach((paint, i) => door(k, x(0.47 + (i - 1) * 0.29), y(0.615), SAFE.h * 0.39 * u, paint))
  const paint = [["deep", "leaf", "gold"], [{ gold: 2, deep: 1 }, "gold", "deep"], [{ ground: 1, deep: 1 }, "sky", "gold"]]
  const M = k.H
  for (let i = 0; i < 26; i++)
    leaf(k, (k.W * (i + 0.5)) / 26 + k.between(-0.01, 0.01) * k.W, k.H * 1.02,
      -Math.PI / 2 + k.between(-0.4, 0.4), M * k.between(0.12, 0.22), M * 0.055, paint[i % 3])
}
// The engine reads SCENES once, when it is imported: swap the scene first.
SCENES.keys = scene
const { renderPlate } = await load("node/index.js")
const { siteArt } = await load("src/covers.js")
const art = siteArt("anyrouter.dev")
writeFileSync(out, renderPlate({ ...art, w: Math.round(W * +scale), h: Math.round(H * +scale), colors: 256 }))
