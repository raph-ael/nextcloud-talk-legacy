// Fails when a program or library of the Windows app needs a runtime library that Windows does
// not bring along (the Visual C++ runtime: VCRUNTIME140.dll, MSVCP140.dll, …). Such an app starts
// on the CI runner and on every developer's machine, where Visual Studio or some other program
// has installed that runtime, and dies on a fresh Windows with "module not found" – so the smoke
// test cannot see it. Our core avoids the dependency by linking the C runtime statically
// (core/.cargo/config.toml). Reads the import tables itself, so it runs on any system:
//
//   node scripts/win-check-imports.cjs dist/win-unpacked
const fs = require('fs')
const path = require('path')

// Redistributable runtimes, not part of Windows. The universal C runtime (ucrtbase.dll,
// api-ms-win-crt-*.dll) is part of Windows 10 and later and may be imported.
const NOT_IN_WINDOWS = /^(vcruntime|msvcp|msvcr|vccorlib|vcomp|concrt|mfc|atl)\d|^ucrtbased\.dll$/i

/** Names of the libraries a PE file imports, delay-loaded ones included. */
function imports(file) {
  const b = fs.readFileSync(file)
  if (b.length < 0x40 || b.readUInt16LE(0) !== 0x5a4d) throw new Error('not a PE file')
  const pe = b.readUInt32LE(0x3c)
  if (b.readUInt32LE(pe) !== 0x4550) throw new Error('not a PE file')
  const sectionCount = b.readUInt16LE(pe + 6)
  const optional = pe + 24
  const magic = b.readUInt16LE(optional)
  if (magic !== 0x10b && magic !== 0x20b) throw new Error('unknown PE format')
  const directories = optional + (magic === 0x20b ? 112 : 96)
  const directoryCount = b.readUInt32LE(directories - 4)
  const sections = optional + b.readUInt16LE(pe + 20)
  const offset = (rva) => {
    for (let i = 0; i < sectionCount; i++) {
      const s = sections + i * 40
      const start = b.readUInt32LE(s + 12)
      const size = Math.max(b.readUInt32LE(s + 8), b.readUInt32LE(s + 16))
      if (rva >= start && rva < start + size) return rva - start + b.readUInt32LE(s + 20)
    }
    throw new Error('address outside of all sections')
  }
  const text = (rva) => {
    const at = offset(rva)
    return b.toString('latin1', at, b.indexOf(0, at))
  }
  const names = []
  // [index of the data directory, size of one entry, where the entry has the library's name]
  for (const [index, size, nameAt] of [[1, 20, 12], [13, 32, 4]]) {
    if (index >= directoryCount) continue
    const rva = b.readUInt32LE(directories + index * 8)
    if (rva === 0) continue
    for (let at = offset(rva); ; at += size) {
      const name = b.readUInt32LE(at + nameAt)
      if (name === 0) break
      names.push(text(name))
    }
  }
  return names
}

function binaries(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = path.join(dir, e.name)
    if (e.isDirectory()) return binaries(p)
    return /\.(exe|dll|node)$/i.test(e.name) ? [p] : []
  })
}

const root = process.argv[2]
if (!root) {
  console.error('usage: win-check-imports.cjs dist/win-unpacked')
  process.exit(2)
}
const files = binaries(root)
if (files.length === 0) {
  console.error(`no programs or libraries in ${root}`)
  process.exit(1)
}
let bad = 0
for (const file of files) {
  const missing = imports(file).filter((name) => NOT_IN_WINDOWS.test(name))
  if (missing.length === 0) continue
  bad++
  console.error(`${path.relative(root, file)} needs ${missing.join(', ')}: not part of Windows`)
}
if (bad > 0) process.exit(1)
console.log(`${files.length} programs and libraries: none needs a runtime that Windows lacks`)
