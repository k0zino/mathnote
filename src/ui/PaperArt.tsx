import type { PaperMode } from '../notebook'

export function PaperArt({ mode }: { mode: PaperMode }) {
  const portrait = mode === 'portrait'
  const width = portrait ? 112 : 156
  const height = portrait ? 154 : 112
  return (
    <svg className="paper-art" viewBox="0 0 200 180" fill="none" aria-hidden="true">
      <defs>
        <pattern id={`grid-${mode}`} width="12" height="12" patternUnits="userSpaceOnUse">
          {mode === 'infinite'
            ? <circle cx="6" cy="6" r="1" fill="currentColor" />
            : <path d="M0 12V0H12" stroke="currentColor" />}
        </pattern>
      </defs>
      {mode === 'infinite' ? (
        <g transform="rotate(-18 112 100)">
          <rect width="230" height="210" fill="url(#grid-infinite)" opacity=".28" />
          {Array.from({ length: 16 }, (_, i) => (
            <path key={i} stroke="currentColor" strokeWidth="1.25" opacity={.42 + i * .036}
              transform={`translate(111 100) rotate(${i * 1.7 - 12}) scale(${1 - i * .012} ${.69 + i * .023})`}
              d="M0 0C-120-163-120 163 0 0S120 163 0 0Z" />
          ))}
        </g>
      ) : (
        <g transform={portrait ? 'translate(61 21) rotate(12 56 77)' : 'translate(30 48) rotate(-10 78 56)'}>
          <rect width={width} height={height} rx="5" fill="#fff" transform="translate(-6 6) rotate(-5 70 64)" opacity=".7"/>
          <rect width={width} height={height} rx="5" fill="white"/>
          <rect width={width} height={height} rx="5" fill={`url(#grid-${mode})`} opacity=".24"/>
          {portrait ? (
            <g stroke="currentColor" strokeLinecap="round">
              <path d="M10 102H102l-4-3m4 3-4 3M34 133V16l-3 4m3-4 3 4"/>
              <path d="M34 102V68C54 18 67 39 84 102Z" fill="currentColor" opacity=".15"/>
              <path d="M13 120C32 120 32 42 55 42S80 121 99 121" strokeWidth="2.8"/>
              <path d="M55 42v60" strokeDasharray="3 3"/>
              <circle cx="55" cy="42" r="3" fill="currentColor"/>
              <text x="67" y="26" fontSize="14" fontFamily="Georgia" fontStyle="italic" stroke="none" fill="currentColor">f(x)</text>
            </g>
          ) : (
            <g stroke="currentColor" strokeWidth="1.5" strokeLinejoin="round">
              <path d="M77 14 119 35 77 57 35 35Z" fill="currentColor" fillOpacity=".08"/>
              <path d="M35 35v43l42 21V57Z" fill="currentColor" fillOpacity=".17"/>
              <path d="M119 35v43L77 99V57Z" fill="currentColor" fillOpacity=".32"/>
              <path d="M77 14v43L35 78m42-21 42 21M35 78l84-43" strokeDasharray="3 3" strokeWidth="1"/>
              <circle cx="35" cy="78" r="2.6" fill="currentColor"/>
              <circle cx="119" cy="35" r="2.6" fill="currentColor"/>
            </g>
          )}
        </g>
      )}
    </svg>
  )
}
