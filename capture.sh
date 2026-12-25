#!/usr/bin/env bash
set -euo pipefail

cd "$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
: "${CAPTURE_URL:?Set CAPTURE_URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR}"
mkdir -p "$CAPTURE_DIR"

started_at=$SECONDS
printf 'START capture.sh url=%s dir=%s\n' "$CAPTURE_URL" "$CAPTURE_DIR"

RUNTIME_DIR="${RUNTIME_DIR:-/home/runner/work/_temp/omgithub-runtime}"
PLAYWRIGHT_RUNTIME="$HOME/.local/share/omgithub-playwright"

cat > "$CAPTURE_DIR/.capture.mjs" <<'JS'
import { createRequire } from 'node:module'
const runtime = process.env.PLAYWRIGHT_RUNTIME
const require = createRequire(`${runtime}/package.json`)
const { chromium } = require('playwright')
import { mkdirSync, readFileSync } from 'node:fs'

const url = process.env.CAPTURE_URL
const output = process.env.CAPTURE_DIR
mkdirSync(output, { recursive: true })

let browser
try {
  const platformConfig = process.platform === 'darwin' ? 'metal.json' : 'linux.json'
  const config = JSON.parse(readFileSync(`${process.env.PLAYWRIGHT_RUNTIME}/${platformConfig}`, 'utf8'))
  if (process.platform === 'linux') {
    process.env.DISPLAY ||= ':' + readFileSync(`${process.env.PLAYWRIGHT_RUNTIME}/display`, 'utf8').trim()
  }
  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 })

  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    const context = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 1, isMobile: name === 'mobile', hasTouch: name === 'mobile' })
    const page = await context.newPage()
    page.setDefaultTimeout(30000)
    const defects = []
    page.on('pageerror', error => defects.push(`pageerror: ${error.message}`))
    page.on('console', message => { if (message.type() === 'error') defects.push(`console: ${message.text()}`) })

    let response
    try {
      response = await page.goto(url, { waitUntil: 'networkidle', timeout: 45000 })
    } catch (error) {
      throw Object.assign(error, { exitCode: 75 })
    }
    if (!response?.ok()) {
      throw Object.assign(new Error(`HTTP ${response?.status() ?? 'navigation'} loading ${url}`), { exitCode: 75 })
    }

    await page.locator('body').waitFor({ state: 'attached', timeout: 30000 })
    await page.waitForFunction(() => document.fonts?.status === 'loaded' || document.readyState === 'complete')
    await page.waitForTimeout(1200)

    const canvas = page.locator('canvas').first()
    await canvas.waitFor({ state: 'visible', timeout: 30000 })

    const startButton = page.locator('#start, [data-start]').first()
    if (await startButton.count()) {
      try {
        await startButton.click({ timeout: 5000 })
        await page.waitForTimeout(1200)
      } catch (error) {
        console.log(`Capture ${name}: start click unavailable: ${error.message}`)
      }
    }

    await page.screenshot({ path: `${output}/final-${name}.png`, fullPage: true, timeout: 30000 })

    const canvasSize = await canvas.evaluate(el => ({ width: el.width, height: el.height }))
    console.log(`Capture ${name}: ${width}x${height}, canvas ${canvasSize.width}x${canvasSize.height}`)

    await context.close()
    if (defects.length) {
      throw new Error(`Rendering defects: ${defects.join('; ')}`)
    }
  }
} catch (error) {
  console.error(error)
  if (error.exitCode) process.exitCode = error.exitCode
  else if (/Timeout|browser|navigation|net::|ERR_/i.test(error.message)) process.exitCode = 75
  else process.exitCode = 1
} finally {
  await browser?.close().catch(() => {})
}
JS

PLAYWRIGHT_RUNTIME="$PLAYWRIGHT_RUNTIME" CAPTURE_URL="$CAPTURE_URL" CAPTURE_DIR="$CAPTURE_DIR" node "$CAPTURE_DIR/.capture.mjs"
status=$?
rm -f "$CAPTURE_DIR/.capture.mjs"
if (( status != 0 )); then
  exit "$status"
fi

printf 'Capture complete (capture.sh timed: %ss)\n' "$((SECONDS-started_at))"
