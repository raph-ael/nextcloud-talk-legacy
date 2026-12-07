// Call tones, generated with WebAudio (no sound files): ringtone, ringback (German/European
// 425 Hz, 1 s on / 4 s off), connected and hang-up; also the message tones (only „Systemton“
// on Linux plays a file, the one of the system sound theme). Loops are scheduled far ahead on the audio
// clock, so a hidden (throttled) window cannot stretch the rhythm.

import type { PlayedSound } from '@shared/core'
import { addOutput, speakerId } from './devices'

let ctx: AudioContext | null = null

/**
 * One context for all tones. It starts on the speaker in use and is registered as an output
 * of the calls, so a new choice moves it at once and not only with the next tone (the test
 * tone of the settings would begin on the old speaker).
 */
function context(): AudioContext {
  if (!ctx) {
    const sinkId = speakerId()
    try {
      ctx = new AudioContext({ latencyHint: 'interactive', ...(sinkId ? { sinkId } : {}) })
    } catch {
      // The device is gone: the system default plays.
      ctx = new AudioContext({ latencyHint: 'interactive' })
    }
    addOutput(ctx)
  }
  if (ctx.state === 'suspended') void ctx.resume()
  return ctx
}

/** One soft note: sine with a short attack and an exponential release (no clicks). */
function note(out: AudioNode, freq: number, at: number, dur: number, peak: number, harmonic = 0): void {
  const c = out.context
  const env = c.createGain()
  env.gain.setValueAtTime(0, at)
  env.gain.linearRampToValueAtTime(peak, at + 0.012)
  env.gain.setValueAtTime(peak, at + Math.max(0.012, dur - 0.06))
  env.gain.exponentialRampToValueAtTime(0.0001, at + dur)
  env.connect(out)
  for (const [f, g] of harmonic ? [[freq, 1], [freq * 2, harmonic]] : [[freq, 1]]) {
    const osc = c.createOscillator()
    osc.type = 'sine'
    osc.frequency.value = f
    const level = c.createGain()
    level.gain.value = g
    osc.connect(level).connect(env)
    osc.start(at)
    osc.stop(at + dur + 0.02)
  }
}

interface Loop {
  out: GainNode
  timer: ReturnType<typeof setInterval>
}

let loop: { kind: string; l: Loop } | null = null

/**
 * Repeats `pattern(out, startTime)` every `period` s, scheduled up to 30 s ahead and topped up
 * every few seconds.
 */
function startLoop(kind: string, period: number, pattern: (out: AudioNode, at: number) => void): void {
  if (loop?.kind === kind) return
  stopTones()
  const c = context()
  const out = c.createGain()
  out.gain.value = 1
  out.connect(c.destination)
  let next = c.currentTime + 0.05
  const fill = () => {
    while (next < c.currentTime + 30) {
      pattern(out, next)
      next += period
    }
  }
  fill()
  loop = { kind, l: { out, timer: setInterval(fill, 5000) } }
}

export function stopTones(): void {
  if (!loop) return
  clearInterval(loop.l.timer)
  const { out } = loop.l
  // Fade instead of a hard cut.
  const t = out.context.currentTime
  out.gain.setValueAtTime(out.gain.value, t)
  out.gain.linearRampToValueAtTime(0, t + 0.05)
  setTimeout(() => out.disconnect(), 120)
  loop = null
}

/** Incoming call: a rising three-note chime, twice, every 3 s. */
export function playRingtone(): void {
  startLoop('ring', 3, (out, at) => {
    const notes = [659.25, 830.61, 987.77]
    for (let rep = 0; rep < 2; rep++) {
      notes.forEach((f, i) => note(out, f, at + rep * 0.62 + i * 0.16, 0.34, 0.16, 0.18))
    }
  })
}

/** Outgoing 1:1, the other side is notified: 425 Hz, 1 s on, 4 s off. */
export function playRingback(): void {
  startLoop('ringback', 5, (out, at) => note(out, 425, at, 1, 0.12))
}

function once(freqs: number[], step: number, dur: number): void {
  stopTones()
  const c = context()
  const t = c.currentTime + 0.03
  freqs.forEach((f, i) => note(c.destination, f, t + i * step, dur, 0.14, 0.1))
}

/** The call is up. */
export function playConnected(): void {
  once([523.25, 783.99], 0.1, 0.16)
}

/** The call ended. */
export function playHangup(): void {
  once([659.25, 440, 329.63], 0.13, 0.18)
}

/**
 * The call is being recorded: two soft, low notes. Plays over whatever runs (does not stop
 * a loop), quieter than the other tones.
 */
export function playRecordingCue(): void {
  const c = context()
  const t = c.currentTime + 0.03
  ;[587.33, 587.33].forEach((f, i) => note(c.destination, f, t + i * 0.28, 0.2, 0.07))
}

/** Device menu: a short, friendly chime on the chosen speaker. */
export function playTestTone(): void {
  const c = context()
  const t = c.currentTime + 0.03
  ;[523.25, 659.25, 783.99, 1046.5].forEach((f, i) => note(c.destination, f, t + i * 0.12, 0.3, 0.12, 0.1))
}

// --- „Nachrichtenton“ (docs/settings.md, „Benachrichtigungen (Desktop)“) -------------------
// Short and softer than the ringtone. Played over whatever runs: a loop goes on.

/** A sine whose pitch falls quickly: a drop. */
function drop(out: AudioNode, at: number): void {
  const c = out.context
  const osc = c.createOscillator()
  osc.type = 'sine'
  osc.frequency.setValueAtTime(1320, at)
  osc.frequency.exponentialRampToValueAtTime(620, at + 0.14)
  const env = c.createGain()
  env.gain.setValueAtTime(0, at)
  env.gain.linearRampToValueAtTime(0.16, at + 0.008)
  env.gain.exponentialRampToValueAtTime(0.0001, at + 0.26)
  osc.connect(env).connect(out)
  osc.start(at)
  osc.stop(at + 0.3)
}

/** A small bell: inharmonic partials with a long, falling tail. */
function bell(out: AudioNode, freq: number, at: number, peak: number): void {
  const c = out.context
  for (const [ratio, gain, len] of [
    [1, 1, 1.1],
    [2.76, 0.3, 0.5],
    [5.4, 0.1, 0.25],
  ]) {
    const osc = c.createOscillator()
    osc.type = 'sine'
    osc.frequency.value = freq * ratio
    const env = c.createGain()
    env.gain.setValueAtTime(0, at)
    env.gain.linearRampToValueAtTime(peak * gain, at + 0.004)
    env.gain.exponentialRampToValueAtTime(0.0001, at + len)
    osc.connect(env).connect(out)
    osc.start(at)
    osc.stop(at + len + 0.02)
  }
}

const OWN_TONES: Record<Exclude<PlayedSound, 'system'>, (out: AudioNode, at: number) => void> = {
  tropfen: (out, at) => drop(out, at),
  pling: (out, at) => [880, 1318.51].forEach((f, i) => note(out, f, at + i * 0.09, 0.22, 0.1, 0.15)),
  gloeckchen: (out, at) => {
    bell(out, 1567.98, at, 0.09)
    bell(out, 2093, at + 0.12, 0.06)
  },
  klopfen: (out, at) => [0, 0.14].forEach((d) => note(out, 392, at + d, 0.09, 0.16, 0.4)),
}

let systemTone: Promise<AudioBuffer | null> | null = null

/** The system file (Linux), fetched and decoded once; `refreshSystemSound` fetches it again. */
function systemBuffer(): Promise<AudioBuffer | null> {
  systemTone ??= window.talk
    .systemSound()
    .then((bytes) => (bytes ? context().decodeAudioData(bytes) : null))
    .catch(() => null)
  return systemTone
}

/** The settings page opens: the system may have another theme by now. */
export function refreshSystemSound(): Promise<boolean> {
  systemTone = null
  return systemBuffer().then((b) => b !== null)
}

/** One message tone; for `system`, the file of the sound theme (nothing when there is none). */
export function playMessageSound(sound: PlayedSound): void {
  if (sound === 'system') {
    void systemBuffer().then((buffer) => {
      if (!buffer) return
      const c = context()
      const src = c.createBufferSource()
      src.buffer = buffer
      const level = c.createGain()
      level.gain.value = 0.8
      src.connect(level).connect(c.destination)
      src.start(c.currentTime + 0.02)
    })
    return
  }
  const c = context()
  OWN_TONES[sound](c.destination, c.currentTime + 0.03)
}
