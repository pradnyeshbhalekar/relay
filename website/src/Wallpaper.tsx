/** Half a flat ring around the planet: the far half passes behind it, the near half in front. */
function half(outer: number, inner: number, isNear: boolean) {
  const flat = .24, out = isNear ? 0 : 1, back = isNear ? 1 : 0
  return `M${-outer} 0A${outer} ${outer * flat} 0 0 ${out} ${outer} 0H${inner}A${inner} ${inner * flat} 0 0 ${back} ${-inner} 0Z`
}

const rings = [
  { outer: 560, inner: 478, opacity: .95 },
  { outer: 466, inner: 392, opacity: .6 },
  { outer: 380, inner: 345, opacity: .28 },
]

function Rings({ isNear = false }: { isNear?: boolean }) {
  return (
    <g fill="url(#wallpaper-ring)">
      {rings.map(ring => <path key={ring.outer} d={half(ring.outer, ring.inner, isNear)} opacity={ring.opacity} />)}
    </g>
  )
}

/** The logo's planet and moon as a desktop picture, lit from the left. */
export function Wallpaper({ className = '' }: { className?: string }) {
  return (
    <svg viewBox="0 0 1600 1000" preserveAspectRatio="xMidYMid slice" aria-hidden="true" className={className}>
      <defs>
        <linearGradient id="wallpaper-sky" x2="0" y2="1">
          <stop stopColor="#0F1117" /><stop offset=".55" stopColor="#1B1E27" /><stop offset="1" stopColor="#2A2C37" />
        </linearGradient>
        {/* Fades slowly at the end, so that it has no visible edge. */}
        <radialGradient id="wallpaper-glow">
          <stop stopColor="#F0482E" stopOpacity=".28" /><stop offset=".2" stopColor="#F0482E" stopOpacity=".2" />
          <stop offset=".4" stopColor="#F0482E" stopOpacity=".115" /><stop offset=".6" stopColor="#F0482E" stopOpacity=".05" />
          <stop offset=".8" stopColor="#F0482E" stopOpacity=".012" /><stop offset="1" stopColor="#F0482E" stopOpacity="0" />
        </radialGradient>
        <radialGradient id="wallpaper-planet" gradientUnits="userSpaceOnUse" cx="130" cy="120" r="470">
          <stop stopColor="#14161C" /><stop offset=".45" stopColor="#1E2028" /><stop offset=".68" stopColor="#5B4A4C" />
          <stop offset=".85" stopColor="#C9A08A" /><stop offset="1" stopColor="#F8EBD6" />
        </radialGradient>
        <linearGradient id="wallpaper-ring" gradientUnits="userSpaceOnUse" x1="-560" x2="560">
          <stop stopColor="#F3EBDC" /><stop offset=".35" stopColor="#CDBBAA" /><stop offset=".6" stopColor="#6D6668" /><stop offset="1" stopColor="#4A4A54" />
        </linearGradient>
        <radialGradient id="wallpaper-moon" cx=".2" cy=".3" r=".85">
          <stop stopColor="#FF7A55" /><stop offset=".45" stopColor="#F0482E" /><stop offset="1" stopColor="#8E2419" />
        </radialGradient>
      </defs>
      <rect width="1600" height="1000" fill="url(#wallpaper-sky)" />
      <g transform="translate(1010 378) rotate(-24)">
        <circle cx="-160" cy="-130" r="700" fill="url(#wallpaper-glow)" />
        <Rings />
        <circle r="250" fill="url(#wallpaper-planet)" />
        <Rings isNear />
        <circle cx="408" cy="84" r="66" fill="url(#wallpaper-moon)" />
      </g>
    </svg>
  )
}
