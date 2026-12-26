// Erzeugt aus icon.svg alle Größen für iOS und Android nach store/overlay: `node store/icon/render.mjs` (braucht Playwright).
import { mkdirSync, readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const { chromium } = createRequire(import.meta.url)('playwright')
const folder = dirname(fileURLToPath(import.meta.url))
const svg = readFileSync(join(folder, 'icon.svg'), 'utf8')
const target = join(folder, '..', 'overlay')
const resources = 'android/app/src/main/res'

const noBackground = (text) => text.replace(/<rect id="background"[^>]*>/, '')
const dark = svg
  .replace(/(<rect id="background"[^>]*)fill="url\(#g\)"/, '$1fill="#0B1220"')
  .replace('<g id="mark" fill="#FFFFFF"', '<g id="mark" fill="url(#g)"')
  .replace('#0D9488', '#2DD4BF')
  .replace('#2563EB', '#60A5FA')
const scaled = (text, factor) =>
  text.replace('<g id="mark"', `<g id="mark" transform="translate(512 512) scale(${factor}) translate(-512 -527)"`)

const images = [
  ['ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon.png', scaled(svg, 1), 1024],
  ['ios/Runner/Assets.xcassets/AppIcon.appiconset/AppIcon-Dark.png', scaled(dark, 1), 1024],
  ['assets/images/app_icon.png', scaled(svg, 1), 1024],
]
for (const [density, factor] of [['mdpi', 1], ['hdpi', 1.5], ['xhdpi', 2], ['xxhdpi', 3], ['xxxhdpi', 4]]) {
  images.push(
    [`${resources}/mipmap-${density}/ic_launcher.png`, scaled(svg, 1), 48 * factor],
    [`${resources}/mipmap-${density}/ic_launcher_foreground.png`, scaled(noBackground(svg), 0.6), 108 * factor],
    [`${resources}/mipmap-${density}/ic_launcher_monochrome.png`, scaled(noBackground(svg), 0.6), 108 * factor],
    [`${resources}/drawable-${density}/ic_notification.png`, scaled(noBackground(svg), 1.2), 24 * factor],
  )
}

const browser = await chromium.launch()
const page = await browser.newPage()
for (const [path, source, size] of images) {
  const file = join(target, path)
  mkdirSync(dirname(file), { recursive: true })
  await page.setViewportSize({ width: size, height: size })
  await page.setContent(`<style>body{margin:0}svg{display:block;width:${size}px;height:${size}px}</style>${source}`)
  await page.screenshot({ path: file, omitBackground: true })
}
await browser.close()
console.log(`${images.length} Bilder`)
