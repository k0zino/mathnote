import { cpSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vite'

// PDF.js looks these up by their original names, including decoder fallbacks
// and per-directory licenses. The packaged app must work with no network.
const pdfjs = fileURLToPath(new URL('./node_modules/pdfjs-dist/', import.meta.url))

export default defineConfig({
  // 相对路径，保证生产模式下 file:// 加载正常
  base: './',
  // The Electron main process uses only built-ins. Ship the bundled renderer
  // with its notices instead of a second copy of every npm dependency.
  build: { outDir: 'dist', emptyOutDir: true, license: { fileName: 'THIRD-PARTY-LICENSES.md' } },
  server: { port: 5173, strictPort: true },
  plugins: [{
    name: 'offline-pdf-resources',
    apply: 'build',
    writeBundle({ dir }) {
      if (!dir) throw new Error('PDF resources require an output directory')
      for (const entry of ['cmaps', 'standard_fonts', 'iccs', 'wasm', 'LICENSE']) {
        cpSync(join(pdfjs, entry), join(dir, 'pdfjs', entry), {
          recursive: true,
          // MathNote renders pages only; it never runs PDF document scripts.
          filter: source => !source.includes('quickjs-eval.'),
        })
      }
    },
  }],
})
