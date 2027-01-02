import { useEffect, useRef, useState } from 'react'
import { Icon } from './icons'

const card = 'rounded-2xl bg-raised shadow-[0_12px_32px_-12px_#0005,0_0_0_1px_var(--line)]'
const press = 'transition-transform duration-150 active:scale-95'

function Face({ name, tint }: { name: string; tint: string }) {
  return (
    <span className={`grid size-11 shrink-0 place-items-center rounded-full text-[15px] font-bold text-white ${tint}`} aria-hidden="true">
      {name.split(' ').map(word => word[0]).join('')}
    </span>
  )
}

/** Goes back to how it was after a while, so the next person can try it too. */
function useBriefly<T>(rest: T, seconds: number) {
  const [value, set] = useState(rest)
  useEffect(() => {
    if (value === rest) return
    const timer = setTimeout(() => set(rest), seconds * 1000)
    return () => clearTimeout(timer)
  }, [value, rest, seconds])
  return [value, set] as const
}

export function CallDemo() {
  const [state, setState] = useState<'ringing' | 'on' | 'ended'>('ringing')
  const [seconds, setSeconds] = useState(0)
  const [isMuted, setMuted] = useState(false)
  useEffect(() => {
    if (state === 'ringing') return
    if (state === 'ended') {
      const timer = setTimeout(() => setState('ringing'), 1800)
      return () => clearTimeout(timer)
    }
    setSeconds(0)
    setMuted(false)
    const timer = setInterval(() => setSeconds(now => now + 1), 1000)
    return () => clearInterval(timer)
  }, [state])
  const round = `grid h-12 flex-1 place-items-center rounded-full text-white ${press}`
  return (
    <div className={`${card} w-full max-w-[340px] p-5`}>
      <div className="flex items-center gap-3.5">
        <Face name="Aisha Khan" tint="bg-brand" />
        <div>
          <p className="text-lg font-bold leading-tight">Aisha Khan</p>
          <p className="text-[15px] tabular-nums text-soft" aria-live="polite">
            {state === 'ringing' && 'Incoming call'}
            {state === 'on' && <span aria-hidden="true">0:{String(seconds % 60).padStart(2, '0')} on this Mac</span>}
            {state === 'on' && <span className="sr-only">On this Mac</span>}
            {state === 'ended' && 'Call ended'}
          </p>
        </div>
      </div>
      <div className={`mt-5 flex gap-2.5 transition-opacity ${state === 'ended' ? 'opacity-30' : ''}`}>
        {state === 'on' && (
          <button
            aria-pressed={isMuted} aria-label="Mute" onClick={() => setMuted(!isMuted)}
            className={`grid h-12 flex-1 place-items-center rounded-full ${press} ${isMuted ? 'bg-ink text-ground' : 'bg-ink/8'}`}>
            <Icon name="mute" />
          </button>
        )}
        <button aria-label={state === 'on' ? 'Hang up' : 'Decline'} disabled={state === 'ended'} onClick={() => setState('ended')} className={`${round} bg-[#DC3A2B]`}>
          <Icon name="hangUp" />
        </button>
        {state !== 'on' && (
          <button aria-label="Answer" disabled={state === 'ended'} onClick={() => setState('on')} className={`${round} bg-call`}>
            <Icon name="phone" />
          </button>
        )}
      </div>
    </div>
  )
}

export function MessageDemo() {
  const [isCopied, setCopied] = useBriefly(false, 2)
  const [text, setText] = useState('')
  const [sent, setSent] = useBriefly('', 5)
  return (
    <div className="grid w-full max-w-[330px] gap-3">
      <div className={`${card} flex items-center justify-between gap-3 p-4`}>
        <div>
          <p className="text-2xl font-bold tabular-nums tracking-wide">482 913</p>
          <p className="text-[13px] text-soft">Login code from your bank</p>
        </div>
        <button onClick={() => setCopied(true)} className={`min-h-11 rounded-full px-4 text-[15px] font-semibold ${press} ${isCopied ? 'bg-call text-white' : 'bg-ink/8'}`}>
          {isCopied ? 'Copied' : 'Copy'}
        </button>
      </div>
      <div className={`${card} p-4`}>
        <p className="font-bold">Ben Carter</p>
        <p className="text-[15px]">Are we still on for eight?</p>
        {sent
          ? <p className="pop ml-auto mt-3 w-fit max-w-full break-words rounded-2xl rounded-br-md bg-brand px-3.5 py-2 text-[15px] text-white">{sent}</p>
          : (
            <form className="mt-3 flex gap-2" onSubmit={event => { event.preventDefault(); setSent(text.trim() || 'See you there!'); setText('') }}>
              <input
                id="reply" value={text} onChange={event => setText(event.target.value)} maxLength={60} autoComplete="off"
                aria-label="Reply to Ben" placeholder="See you there!"
                className="h-11 w-full min-w-0 rounded-full bg-ink/6 px-4 text-base outline-offset-0 placeholder:text-soft" />
              <button aria-label="Send" className={`grid size-11 shrink-0 place-items-center rounded-full bg-brand text-white ${press}`}><Icon name="send" /></button>
            </form>
          )}
      </div>
    </div>
  )
}

export function CopyDemo() {
  const [place, setPlace] = useState<'phone' | 'mac'>('phone')
  const isOnMac = place === 'mac'
  const clip = 'rounded-xl px-3.5 py-2.5 text-[15px] font-medium'
  return (
    <div className="w-full max-w-[330px]">
      <div className="grid grid-cols-[2fr_3fr] items-end gap-3">
        {(['phone', 'mac'] as const).map(device => (
          <div key={device}>
            <div className={`${card} grid place-items-center p-2.5 ${device === 'phone' ? 'h-44 rounded-3xl' : 'h-32'}`}>
              {(device === place || isOnMac) && (
                <span className={`${clip} text-center ${device === place ? 'pop bg-moon text-night' : 'bg-ink/8 text-soft'}`}>14 Orchard Lane</span>
              )}
            </div>
            <p className="mt-2 text-center text-[13px] text-soft">{device === 'phone' ? 'Phone' : 'Mac'}</p>
          </div>
        ))}
      </div>
      <button onClick={() => setPlace(isOnMac ? 'phone' : 'mac')} className={`mx-auto mt-4 flex min-h-11 items-center gap-2 rounded-full bg-ink px-5 text-[15px] font-semibold text-ground ${press}`}>
        <Icon name="copy" className="size-4.5" />{isOnMac ? 'Start again' : 'Copy on the phone'}
      </button>
    </div>
  )
}

const files = [
  { name: 'Lake at seven.jpg', size: '2.4 MB', sky: 'from-[#F7B58A] to-[#8C5B7E]', land: '#3B3250', sun: '62%' },
  { name: 'Morning run.jpg', size: '3.1 MB', sky: 'from-[#BFE0EE] to-[#F6E7C8]', land: '#4E7A5B', sun: '24%' },
  { name: 'Late train.jpg', size: '1.9 MB', sky: 'from-[#1D2747] to-[#4A3C78]', land: '#0E1222', sun: '76%' },
]

function Picture({ file, className }: { file: (typeof files)[number]; className: string }) {
  return (
    <span aria-hidden="true" className={`relative block overflow-clip bg-linear-to-b ${file.sky} ${className}`}>
      <span className="absolute top-[22%] aspect-square w-[20%] rounded-full bg-[#FFF3D6]" style={{ left: file.sun }} />
      <svg viewBox="0 0 100 40" preserveAspectRatio="none" className="absolute inset-x-0 bottom-0 h-[46%] w-full">
        <path d="M0 24 Q18 4 38 18 T74 12 T100 20 V40 H0z" fill={file.land} opacity=".65" />
        <path d="M0 32 Q28 18 54 28 T100 26 V40 H0z" fill={file.land} />
      </svg>
    </span>
  )
}

export function FilesDemo() {
  const [index, setIndex] = useState(0)
  const list = useRef<HTMLDivElement>(null)
  function move(step: number) {
    const next = Math.min(Math.max(index + step, 0), files.length - 1)
    setIndex(next)
    list.current?.querySelectorAll('button')[next]?.focus()
  }
  return (
    <div className="grid w-full max-w-[560px] items-center gap-5 sm:grid-cols-[1.1fr_1fr]">
      <div
        ref={list} className={`${card} overflow-clip p-2`}
        onKeyDown={event => {
          const step = { ArrowDown: 1, ArrowUp: -1 }[event.key]
          if (step) { event.preventDefault(); move(step) }
        }}>
        <p className="flex items-center gap-2 px-2.5 pb-2 pt-1.5 text-[13px] text-soft"><Icon name="folder" className="size-4" />Phone › DCIM › Camera</p>
        {files.map((file, place) => (
          <button
            key={file.name} aria-pressed={place === index} onClick={() => setIndex(place)}
            className={`flex w-full items-center gap-3 rounded-xl p-2 text-left outline-offset-[-3px] ${place === index ? 'bg-brand text-white' : 'hover:bg-ink/6'}`}>
            <Picture file={file} className="size-10 shrink-0 rounded-lg" />
            <span className="min-w-0">
              <span className="block truncate text-[15px] font-medium">{file.name}</span>
              <span className={`block text-[13px] ${place === index ? 'text-white/85' : 'text-soft'}`}>{file.size}</span>
            </span>
          </button>
        ))}
      </div>
      <div key={index} className={`pop ${card} p-2 max-sm:hidden`}>
        <Picture file={files[index]} className="aspect-[4/3] w-full rounded-xl" />
        <p className="truncate px-1.5 pb-1 pt-2.5 text-[13px] font-medium">{files[index].name}</p>
      </div>
    </div>
  )
}

export function FindDemo() {
  const [isRinging, setRinging] = useBriefly(false, 5)
  return (
    <div className="flex items-center gap-7 sm:gap-10">
      <div className={`grid h-48 w-24 place-items-center rounded-[22px] shadow-[0_0_0_4px_#000,0_0_0_5px_#fff3] transition-colors duration-300 ${isRinging ? 'bg-moon text-night' : 'bg-night text-cream'}`}>
        {isRinging ? <Icon name="bell" className="ringing size-8" /> : <span className="text-2xl font-bold">9:41</span>}
      </div>
      <div>
        <p className="text-4xl font-bold tabular-nums tracking-[-0.03em]">82%</p>
        <div className="mt-2 h-2 w-28 overflow-clip rounded-full bg-ink/12" aria-hidden="true"><div className="h-full w-[82%] rounded-full bg-call" /></div>
        <button onClick={() => setRinging(!isRinging)} className={`mt-6 flex min-h-11 items-center gap-2 rounded-full bg-ink px-5 text-[15px] font-semibold text-ground ${press}`}>
          <Icon name="bell" className="size-4.5" />{isRinging ? 'Stop' : 'Ring phone'}
        </button>
      </div>
    </div>
  )
}

const parts = [
  ['Calls', true], ['Texts', true], ['Notifications', true], ['Copying', true], ['Files', false], ['Call sound', false], ['Touchpad', false],
] as const

export function AwayDemo() {
  const [isAway, setAway] = useState(true)
  return (
    <div className="w-full max-w-[330px]">
      <div className="relative grid grid-cols-2 rounded-full bg-ink/8 p-1">
        <span aria-hidden="true" className={`absolute inset-y-1 left-1 w-[calc(50%-4px)] rounded-full bg-ink transition-transform duration-300 ${isAway ? 'translate-x-full' : ''}`} />
        {[['Same Wi-Fi', false], ['Away', true]].map(([name, value]) => (
          <button key={String(name)} aria-pressed={isAway === value} onClick={() => setAway(Boolean(value))} className={`relative min-h-11 rounded-full text-[15px] font-semibold transition-colors duration-300 ${isAway === value ? 'text-ground' : ''}`}>{name}</button>
        ))}
      </div>
      <ul className="mt-5 flex flex-wrap gap-2">
        {parts.map(([name, worksAway]) => {
          const isOn = !isAway || worksAway
          return (
            <li key={name} className={`flex items-center gap-1.5 rounded-full px-3.5 py-2 text-[15px] font-medium transition-colors duration-300 ${isOn ? 'bg-ink text-ground' : 'text-soft ring-1 ring-inset ring-line'}`}>
              {isOn && <Icon name="check" className="size-4" />}{name}<span className="sr-only">{isOn ? ' works' : ' needs the same Wi-Fi'}</span>
            </li>
          )
        })}
      </ul>
    </div>
  )
}
