// Setzt die Bilder aus dem Prüfstand mit Überschrift zusammen (`store/listing/render.sh`), dazu die Titelgrafik für Google Play.
import { mkdirSync, readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

export const shots = [
  ['01-heute', 'Jeden Morgen wissen,\nwas dran ist', 'Know what to do\nevery morning'],
  ['04-ernaehrung', 'Kalorien und Makros\nim Blick', 'Calories and macros\nat a glance'],
  ['60-gym-live', 'Übungen in 3D,\njeder Satz notiert', 'Exercises in 3D,\nevery set logged'],
  ['02-verlauf', 'Alle Trainings\nan einem Ort', 'All your workouts\nin one place'],
  ['22-trophaeen', 'Trophäen für\ndeine Meilensteine', 'Trophies for\nyour milestones'],
]
/** Größen laut App Store Connect (6,9 Zoll, iPad 13 Zoll) und Play Console (höchstens 2 : 1). */
export const devices = [
  { name: 'store-iphone', width: 1320, height: 2868 },
  { name: 'store-ipad', width: 2064, height: 2752 },
  { name: 'store-android', width: 1080, height: 2160 },
]

if (process.argv.includes('--names')) {
  console.log(shots.map(([name]) => name).join(','))
  process.exit()
}

const { chromium } = createRequire(import.meta.url)('playwright')
const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
const data = (path, type) => `data:${type};base64,${readFileSync(join(root, path)).toString('base64')}`
const font = [600, 700]
  .map((weight) => `@font-face{font-family:Inter;font-weight:${weight};src:url(${data(`test/screenshots/fonts/Inter-${weight}.ttf`, 'font/ttf')})}`)
  .join('')
const style = (width, height) => `<style>${font}*{margin:0;box-sizing:border-box}body{width:${width}px;height:${height}px;
  overflow:hidden;font-family:Inter;color:#fff;background:linear-gradient(160deg,#0B7A70,#1D4ED8)}</style>`

const browser = await chromium.launch()
const page = await browser.newPage()
const save = async (path, width, height, html) => {
  mkdirSync(dirname(path), { recursive: true })
  await page.setViewportSize({ width, height })
  await page.setContent(style(width, height) + html)
  await page.evaluate(() => document.fonts.ready)
  await page.screenshot({ path })
}

for (const [language, folder, index] of [['de', 'build/screenshots-store', 1], ['en', 'build/screenshots-store-en', 2],
  ['en-US', 'build/screenshots-store-us', 2]]) {
  for (const { name, width, height } of devices) {
    for (const [number, shot] of shots.entries()) {
      const image = data(`${folder}/${name}/hell/${shot[0]}.png`, 'image/png')
      const unit = Math.min(width, height / 2)
      await save(join(root, 'build/store-bilder', language, name, `${number + 1}.png`), width, height,
        `<h1 style="white-space:pre-line;text-align:center;font-size:${unit * 0.082}px;line-height:1.15;letter-spacing:-.02em;
          padding-top:${height * 0.05}px">${shot[index]}</h1>
        <img src="${image}" style="position:absolute;left:50%;top:${height * 0.19}px;height:${height * 0.77}px;
          transform:translateX(-50%);border-radius:${unit * 0.07}px;border:${unit * 0.012}px solid #0B1220;
          box-shadow:0 ${unit * 0.02}px ${unit * 0.08}px #0006">`)
    }
  }
  const title = JSON.parse(readFileSync(join(root, 'store/store.json'), 'utf8')).APP_NAME || 'Name'
  const line = language === 'de' ? 'Training, Ernährung und Erholung' : 'Training, nutrition and recovery'
  const mark = readFileSync(join(root, 'store/icon/icon.svg'), 'utf8').replace(/<rect id="background"[^>]*>/, '')
  await save(join(root, 'build/store-bilder', language, 'titelgrafik.png'), 1024, 500,
    `<div style="display:flex;align-items:center;gap:24px;height:100%;padding:0 72px"><div style="width:260px">${mark}</div>
      <div><h1 style="font-size:72px;letter-spacing:-.02em">${title}</h1><p style="font-size:32px;font-weight:600">${line}</p></div></div>`)
}
const icon = readFileSync(join(root, 'store/icon/icon.svg'), 'utf8')
await save(join(root, 'build/store-bilder/symbol-512.png'), 512, 512, `<div style="width:512px;height:512px">${icon}</div>`)
await browser.close()
console.log('Fertig: build/store-bilder')
