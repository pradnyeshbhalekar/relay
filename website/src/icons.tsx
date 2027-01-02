const paths = {
  phone: 'M5 4h4l2 5-2.5 1.5a11 11 0 0 0 5 5L15 13l5 2v4a2 2 0 0 1-2 2A16 16 0 0 1 3 6a2 2 0 0 1 2-2',
  hangUp: 'M3 14c0-5 18-5 18 0v2l-5 1v-3c-2.500-.8-5.500-.8-8 0v3l-5-1z',
  mute: 'M9 9v2a3 3 0 0 0 5 2.200M15 10V6a3 3 0 0 0-5.900-.7M6 11a6 6 0 0 0 9.500 4.900M18 11a6 6 0 0 1-.5 2.400M12 17v4M4 3l16 18',
  copy: 'M9 9h10a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V10a1 1 0 0 1 1-1M16 9V4a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h3',
  bell: 'M6 9a6 6 0 0 1 12 0c0 6 2 7 2 8H4c0-1 2-2 2-8M10 20a2 2 0 0 0 4 0',
  check: 'M5 12.500 10 17.500 19.500 7',
  folder: 'M3 7a2 2 0 0 1 2-2h4l2 2.500h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z',
  send: 'M12 19V5M6 11l6-6 6 6',
  play: 'M7 4.500v15l12-7.500z',
  pause: 'M8 5v14M16 5v14',
}

export function Icon({ name, className = 'size-5' }: { name: keyof typeof paths; className?: string }) {
  const isSolid = name === 'play' || name === 'hangUp'
  return (
    <svg
      viewBox="0 0 24 24" aria-hidden="true" className={className} fill={isSolid ? 'currentColor' : 'none'}
      stroke="currentColor" strokeWidth={name === 'pause' ? 4 : 1.8} strokeLinecap="round" strokeLinejoin="round">
      <path d={paths[name]} />
    </svg>
  )
}
