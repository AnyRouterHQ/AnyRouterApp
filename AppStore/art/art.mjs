// Draws AppStore/art/universal.png from duyet/art-engine: node art.mjs <art-engine dir> <out.png> [scale]
import { writeFileSync } from "node:fs"
import { join, resolve } from "node:path"
const [engine, out, scale = "1"] = process.argv.slice(2)
const load = (f) => import(join(resolve(engine), f))
const { SCENES } = await load("src/scenes.js")
const { keys } = await load("src/sites.js")
const { leaf } = await load("src/orchard.js")

// Apple's universal creative asset and its art safe area (1402x962 at 1921,660).
const W = 5244, H = 2950
// The box the site scene is drawn in, placed so the key and the doors sit inside the safe area.
const BOX = { w: 1455, h: 970, x: 1935, y: 652 }

const scene = (k) => {
  const s = (v) => Math.round(v * +scale)
  const b = { w: s(BOX.w), h: s(BOX.h), x: s(BOX.x), y: s(BOX.y) }
  const full = { W: k.W, H: k.H, S: k.S, wide: k.wide, stroke: k.stroke, fill: k.fill, within: k.within, cloth: k.cloth }
  k.cloth("ground", { size: full.S * 0.03 })
  const move = (points) => points.map(([x, y]) => [x + b.x, y + b.y])
  // The site card has its own leaves along its lower edge; here they belong to the lower edge of the canvas.
  const leafy = (points) => points.some(([, y]) => y > b.h * 0.99)
  Object.assign(k, {
    W: b.w, H: b.h, S: b.h, wide: true, cloth: () => {},
    stroke: (p, ...rest) => leafy(p) || full.stroke(move(p), ...rest),
    fill: (p, ...rest) => leafy(p) || full.fill(move(p), ...rest),
    within: (p, f) => leafy(p) || full.within(move(p), f),
  })
  keys(k)
  Object.assign(k, full)
  const paint = [["deep", "leaf", "gold"], [{ gold: 2, deep: 1 }, "gold", "deep"], [{ ground: 1, deep: 1 }, "sky", "gold"]]
  const M = full.H
  for (let i = 0; i < 26; i++)
    leaf(k, (full.W * (i + 0.5)) / 26 + k.between(-0.01, 0.01) * full.W, full.H * 1.02,
      -Math.PI / 2 + k.between(-0.4, 0.4), M * k.between(0.12, 0.22), M * 0.055, paint[i % 3])
}
// The engine reads SCENES once, when it is imported: swap the scene first.
SCENES.keys = scene
const { renderPlate } = await load("node/index.js")
const { siteArt } = await load("src/covers.js")
const art = siteArt("anyrouter.dev")
writeFileSync(out, renderPlate({ ...art, w: Math.round(W * +scale), h: Math.round(H * +scale), colors: 256 }))
