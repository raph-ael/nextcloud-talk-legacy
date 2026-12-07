// Linux: the message tone of the system sound theme (freedesktop sound theme spec), for
// „Nachrichtenton: Systemton“ (docs/settings.md). Many notification daemons (COSMIC, GNOME)
// play nothing for a notification without a sound hint, and Electron sends none, so the
// window plays this file itself. No extra programs, no network: only files and gsettings.

import { execFile } from 'node:child_process'
import { existsSync, readFileSync, statSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'

/** Most specific first; the spec drops the last part of the name when nothing is found. */
const NAMES = ['message-new-instant', 'message-new', 'message']
const EXTENSIONS = ['.oga', '.ogg', '.wav']
const MAX_BYTES = 2 * 1024 * 1024

/** The tone file, or null: not Linux, event sounds off, or no theme has one (Flatpak). */
export async function systemSoundFile(): Promise<string | null> {
  if (process.platform !== 'linux') return null
  if ((await gsetting('event-sounds')) === 'false') return null
  const theme = (await gsetting('theme-name')) || kdeTheme() || 'freedesktop'
  const bases = soundDirs()
  const chain = themeChain(theme, bases)
  for (const name of NAMES) {
    for (const t of chain) {
      const file = findIn(t, name, bases)
      if (file) return file
    }
  }
  return null
}

/** The bytes of a tone file, or null (gone, unreadable, too big). */
export function readSound(file: string): Buffer | null {
  try {
    if (statSync(file).size > MAX_BYTES) return null
    return readFileSync(file)
  } catch {
    return null
  }
}

/** A key of org.gnome.desktop.sound without quotes, or null (no gsettings, no schema). */
function gsetting(key: string): Promise<string | null> {
  return new Promise((done) => {
    execFile('gsettings', ['get', 'org.gnome.desktop.sound', key], { timeout: 1500 }, (err, out) => {
      if (err) return done(null)
      const v = out.trim().replace(/^'(.*)'$/, '$1')
      done(v || null)
    })
  })
}

/** KDE keeps its sound theme in kdeglobals, `[Sounds] Theme=`. */
function kdeTheme(): string | null {
  const file = join(process.env.XDG_CONFIG_HOME || join(homedir(), '.config'), 'kdeglobals')
  const ini = readIni(file)
  return ini?.['Sounds']?.['Theme'] || null
}

function soundDirs(): string[] {
  const home = process.env.XDG_DATA_HOME || join(homedir(), '.local/share')
  const data = (process.env.XDG_DATA_DIRS || '/usr/local/share:/usr/share').split(':').filter(Boolean)
  return [home, ...data].map((d) => join(d, 'sounds'))
}

/** The theme, what it inherits (depth first), then `freedesktop` as the spec's fallback. */
function themeChain(theme: string, bases: string[]): string[] {
  const out: string[] = []
  const visit = (t: string) => {
    if (out.includes(t) || out.length > 10) return
    out.push(t)
    for (const parent of themeIndex(t, bases).inherits) visit(parent)
  }
  visit(theme)
  if (!out.includes('freedesktop')) out.push('freedesktop')
  return out
}

function themeIndex(theme: string, bases: string[]): { dirs: string[]; inherits: string[] } {
  for (const base of bases) {
    const ini = readIni(join(base, theme, 'index.theme'))
    const head = ini?.['Sound Theme']
    if (!head) continue
    // The spec separates with commas; some themes (Pop) with spaces.
    const list = (v: string | undefined) => (v ?? '').split(/[,\s]+/).filter(Boolean)
    return { dirs: list(head['Directories']), inherits: list(head['Inherits']) }
  }
  return { dirs: [], inherits: [] }
}

function findIn(theme: string, name: string, bases: string[]): string | null {
  const { dirs } = themeIndex(theme, bases)
  const subdirs = [...new Set(['stereo', ...dirs])]
  for (const base of bases) {
    for (const sub of subdirs) {
      for (const ext of EXTENSIONS) {
        const file = join(base, theme, sub, name + ext)
        if (existsSync(file)) return file
      }
    }
  }
  return null
}

function readIni(file: string): Record<string, Record<string, string>> | null {
  let text: string
  try {
    text = readFileSync(file, 'utf8')
  } catch {
    return null
  }
  const out: Record<string, Record<string, string>> = {}
  let section: Record<string, string> | null = null
  for (const raw of text.split('\n')) {
    const line = raw.trim()
    if (!line || line.startsWith('#') || line.startsWith(';')) continue
    const head = /^\[(.+)\]$/.exec(line)
    if (head) {
      section = out[head[1]] ??= {}
      continue
    }
    const eq = line.indexOf('=')
    if (section && eq > 0) section[line.slice(0, eq).trim()] = line.slice(eq + 1).trim()
  }
  return out
}
