import { useRef, useState } from 'react'
import { Icon } from './icons'
import { Wallpaper } from './Wallpaper'

/** A phone that moves the pointer on a Mac, like the real one. */
export function Touchpad() {
  const screen = useRef<HTMLDivElement>(null)
  const play = useRef<HTMLButtonElement>(null)
  const pointer = useRef<HTMLDivElement>(null)
  const touch = useRef<{ x: number; y: number; moved: number; start: number } | null>(null)
  const [at, setAt] = useState({ x: 70, y: 74 })
  const [isPlaying, setPlaying] = useState(false)
  const [isUsed, setUsed] = useState(false)
  const [clicks, setClicks] = useState(0)

  /** In percent of the Mac's screen. */
  function move(x: number, y: number) {
    setUsed(true)
    setAt(now => ({ x: Math.min(Math.max(now.x + x, 0), 97), y: Math.min(Math.max(now.y + y, 0), 95) }))
  }

  function click() {
    setUsed(true)
    setClicks(now => now + 1)
    const tip = pointer.current!.getBoundingClientRect(), button = play.current!.getBoundingClientRect()
    const isOver = tip.left >= button.left && tip.left <= button.right && tip.top >= button.top && tip.top <= button.bottom
    if (isOver) setPlaying(now => !now)
  }

  const button = 'h-11 rounded-full bg-white/10 text-[13px] font-semibold transition-colors active:bg-white/25'
  return (
    <section className="overflow-clip bg-night py-[clamp(4rem,9vw,8rem)] text-cream">
      <div className="mx-auto grid w-full max-w-[1200px] gap-x-12 gap-y-12 px-5 sm:px-8">
        <div className="max-w-[640px]">
          <h2 className="text-balance text-[clamp(2rem,4.6vw,3.5rem)] font-bold leading-[1.04] tracking-[-0.03em]">Your phone runs the Mac, too</h2>
          <p className="mt-5 max-w-[52ch] text-lg text-cream/75">
            Pause the film, turn it down or lock the screen from the sofa. Or use your phone as a touchpad and keyboard. Try it: slide
            on the phone, then tap the play button.
          </p>
        </div>
        <div className="fixed-text grid grid-cols-[minmax(0,1fr)_minmax(118px,24%)] items-end gap-[clamp(14px,4vw,56px)]">
          <div className="sm:px-[3.7%]">
            <div className="rounded-t-[clamp(10px,1.6vw,20px)] bg-black p-[clamp(5px,.9vw,11px)] shadow-[inset_0_0_0_1.5px_#8A8D93]">
              <div ref={screen} className="relative aspect-[16/10] overflow-clip rounded-[clamp(5px,.8vw,10px)]">
                <Wallpaper className="absolute inset-0 size-full" />
                <div className="absolute bottom-[9%] left-[6%] flex w-[min(74%,390px)] items-center gap-[clamp(8px,1.4vw,16px)] rounded-[clamp(10px,1.4vw,18px)] bg-black/70 p-[clamp(8px,1.3vw,16px)] backdrop-blur-md">
                  <button
                    ref={play} aria-label={isPlaying ? 'Pause' : 'Play'} onClick={() => setPlaying(!isPlaying)}
                    className="grid size-[clamp(38px,5vw,60px)] shrink-0 place-items-center rounded-full bg-brand text-white">
                    <Icon name={isPlaying ? 'pause' : 'play'} className="size-[46%]" />
                  </button>
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-[clamp(13px,1.5vw,18px)] font-bold">Low Orbit</p>
                    <p className="truncate text-[13px] text-cream/70">The Long Way Home</p>
                    <div className="mt-2 h-1 overflow-clip rounded-full bg-white/20" aria-hidden="true">
                      <div className="h-full rounded-full bg-cream transition-[width] ease-linear" style={{ width: isPlaying ? '100%' : '28%', transitionDuration: isPlaying ? '40s' : '.4s' }} />
                    </div>
                  </div>
                </div>
                <div ref={pointer} aria-hidden="true" className="pointer-events-none absolute" style={{ left: `${at.x}%`, top: `${at.y}%` }}>
                  {clicks > 0 && <span key={clicks} className="ripple absolute -left-5 -top-5 size-10 rounded-full border-2 border-cream opacity-0" />}
                  <svg viewBox="0 0 16 22" className="w-[clamp(13px,1.6vw,20px)] drop-shadow-[0_2px_3px_#0008]">
                    <path d="M1 1v16.500l4-3.800 2.800 6.600 3-1.300-2.800-6.400h5.500z" fill="#000" stroke="#fff" strokeWidth="1.4" strokeLinejoin="round" />
                  </svg>
                </div>
              </div>
            </div>
            <div aria-hidden="true" className="relative -mx-[4%] h-[clamp(8px,1.3vw,15px)] rounded-b-[14px] bg-linear-to-b from-[#A4A7AE] to-[#5F6269]">
              <span className="absolute left-1/2 h-1/2 w-[14%] -translate-x-1/2 rounded-b-lg bg-[#6F727A]" />
            </div>
          </div>
          <div className="relative mb-[7px] aspect-[9/18.500] rounded-[clamp(20px,2.800vw,36px)] bg-[#1C1C1D] p-[clamp(7px,1vw,13px)] shadow-[0_0_0_6px_#000,0_0_0_7px_#fff4,0_30px_60px_-10px_#000]">
            <div className="flex h-full flex-col gap-2 pt-2">
              <p className="px-1.5 text-[13px] font-semibold">Touchpad</p>
              <div
                role="group" tabIndex={0} aria-label="Touchpad. Use the arrow keys to move the pointer, and Return to click."
                className="grid flex-1 cursor-grab touch-none select-none place-items-center rounded-[clamp(12px,1.6vw,22px)] bg-white/8 p-2 text-center text-[13px] leading-snug text-cream/70 active:cursor-grabbing active:bg-white/12"
                onKeyDown={event => {
                  const step = { ArrowLeft: [-4, 0], ArrowRight: [4, 0], ArrowUp: [0, -5], ArrowDown: [0, 5] }[event.key]
                  if (step) move(step[0], step[1])
                  else if (event.key === 'Enter' || event.key === ' ') click()
                  else return
                  event.preventDefault()
                }}
                onPointerDown={event => {
                  event.currentTarget.setPointerCapture(event.pointerId)
                  touch.current = { x: event.clientX, y: event.clientY, moved: 0, start: event.timeStamp }
                }}
                onPointerMove={event => {
                  const last = touch.current
                  if (!last) return
                  const x = event.clientX - last.x, y = event.clientY - last.y, size = screen.current!.getBoundingClientRect()
                  touch.current = { x: event.clientX, y: event.clientY, moved: last.moved + Math.hypot(x, y), start: last.start }
                  // The pointer goes further than your finger, as with the real one.
                  const speed = size.width / 260
                  move((x * Math.max(speed, 1.3) / size.width) * 100, (y * Math.max(speed, 1.3) / size.height) * 100)
                }}
                onPointerUp={event => {
                  const last = touch.current
                  touch.current = null
                  if (last && last.moved < 8 && event.timeStamp - last.start < 400) click()
                }}
                onPointerCancel={() => { touch.current = null }}>
                <span className={`transition-opacity duration-500 ${isUsed ? 'opacity-0' : ''}`}>Slide here.<br />Tap to click.</span>
              </div>
              <button onClick={click} className={button}>Click</button>
            </div>
          </div>
        </div>
        <p className="text-[15px] text-cream/70">The touchpad stays off until you allow it, and does nothing while your Mac is locked.</p>
      </div>
    </section>
  )
}
