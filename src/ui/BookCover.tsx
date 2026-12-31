import type { PaperMode } from '../notebook'

// Fine line drawings printed on the cloth covers.
export function BookCover({ mode }: { mode: PaperMode }) {
  const landscape = mode === 'landscape'
  return <span aria-hidden="true" className={`binding ${mode}`}>
    <svg viewBox={landscape ? '0 0 204 148' : '0 0 148 204'} fill="none">
      <g stroke="currentColor" strokeWidth=".6">
        {mode === 'portrait' && <>
          {Array.from({length: 30}, (_, i) =>
            <ellipse key={i} cx="79" cy="108" rx="53" ry="21" transform={`rotate(${i * 6} 79 108)`} />)}
          <circle cx="79" cy="108" r="13" fill="currentColor" stroke="none"/>
          <path d="M79 29v158M24 108h110" opacity=".7"/>
        </>}
        {landscape && <>
          {Array.from({length: 26}, (_, i) =>
            <path key={i} d={`M-10 ${76 + i * 3.7}Q${90 + i * 1.8} ${-50 + i * 9} 217 ${91 - i * 2.4}`}/>)}
          <circle cx="152" cy="43" r="19" fill="currentColor" stroke="none"/>
        </>}
        {mode === 'infinite' && <g transform="translate(79 103) rotate(-52)">
          {Array.from({length: 24}, (_, i) =>
            <path key={i} transform={`rotate(${i * 1.6 - 18}) scale(${1 - i * .008} ${.62 + i * .02})`}
              d="M0 0C-95-119-95 119 0 0S95 119 0 0Z"/>)}
        </g>}
      </g>
      <text x="20" y="19" fill="currentColor" fontSize="7.2" fontFamily="Georgia" letterSpacing="1">MathNote</text>
    </svg>
    <i />
  </span>
}
