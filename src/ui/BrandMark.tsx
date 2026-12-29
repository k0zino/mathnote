export function BrandMark() {
  return (
    <svg className="brand-logo" viewBox="0 0 512 512" aria-hidden="true">
      <defs>
        <linearGradient id="mn-logo-bg" x1="76" y1="32" x2="436" y2="488" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#5d86ff" />
          <stop offset="0.52" stopColor="#3b64dc" />
          <stop offset="1" stopColor="#2143b4" />
        </linearGradient>
        <linearGradient id="mn-logo-ink" x1="256" y1="178" x2="256" y2="352" gradientUnits="userSpaceOnUse">
          <stop offset="0" stopColor="#4f7cf6" />
          <stop offset="1" stopColor="#2249c5" />
        </linearGradient>
      </defs>
      <rect width="512" height="512" rx="118" fill="url(#mn-logo-bg)" />
      <g transform="rotate(-5 256 256)">
        <rect x="118" y="72" width="276" height="368" rx="36" fill="#ffffff" />
        <rect
          x="144"
          y="314"
          width="224"
          height="32"
          rx="16"
          fill="#ffd66b"
          transform="rotate(-2.2 256 330)"
        />
        <path
          d="M 170 342 C 175 296 185 226 203 200 C 212 187 226 189 233 204 L 256 266 L 279 204 C 286 189 300 187 309 200 C 327 226 337 296 342 342"
          fill="none"
          stroke="url(#mn-logo-ink)"
          strokeWidth="34"
          strokeLinecap="round"
          strokeLinejoin="round"
        />
      </g>
      <g fill="#ffe08a">
        <path d="M 430 76 C 432.5 94 439 101 457 104 C 439 107 432.5 114 430 132 C 427.5 114 421 107 403 104 C 421 101 427.5 94 430 76 Z" />
        <path
          d="M 465 140 C 466.2 148 469.5 151.5 478 153 C 469.5 154.5 466.2 158 465 166 C 463.8 158 460.5 154.5 452 153 C 460.5 151.5 463.8 148 465 140 Z"
          opacity="0.92"
        />
      </g>
    </svg>
  )
}
