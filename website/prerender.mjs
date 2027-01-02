// Puts the page's text into index.html, so it's there before scripts load, and for search engines.
import { readFileSync, rmSync, writeFileSync } from 'node:fs'
import { html } from './.ssr/page.js'

const file = 'dist/index.html', page = readFileSync(file, 'utf8')
if (!page.includes('<!--page-->')) throw new Error('index.html has no place for the page')
writeFileSync(file, page.replace('<!--page-->', () => html()))
rmSync('.ssr', { recursive: true })
