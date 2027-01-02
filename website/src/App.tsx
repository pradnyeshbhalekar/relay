import { AwayDemo, CallDemo, CopyDemo, FilesDemo, FindDemo, MessageDemo } from './demos'
import { downloads } from './downloads'
import { Logo, Splash } from './Logo'
import { Touchpad } from './Touchpad'

const wide = 'mx-auto w-full max-w-[1200px] px-5 sm:px-8'
const title = 'text-balance text-[clamp(2rem,4.6vw,3.5rem)] font-bold leading-[1.04] tracking-[-0.03em]'
const pill = 'inline-flex min-h-12 items-center justify-center rounded-full px-7 font-semibold transition-colors duration-200'

export function App() {
  return (
    <>
      <Splash />
      <Header />
      <main id="top">
        <Hero />
        <Features />
        <Touchpad />
        <Privacy />
        <Download />
      </main>
      <footer className="border-t border-line">
        <div className={`${wide} flex items-center justify-between py-8`}>
          <span className="font-bold">Relay</span>
          <a className="underline-offset-4 hover:underline" href="https://github.com/pradnyeshbhalekar/relay">Code on GitHub</a>
        </div>
      </footer>
    </>
  )
}

function Header() {
  const link = 'rounded-full px-3 py-2.5 transition-colors hover:bg-ink/8'
  return (
    <header className="sticky top-0 z-40 bg-ground/85 backdrop-blur-lg">
      <div className={`${wide} flex h-[68px] items-center justify-between`}>
        <a href="#top" className="flex items-center gap-2.5 rounded-lg text-xl font-bold"><Logo className="w-11" />Relay</a>
        <nav className="flex items-center gap-1 text-[15px] font-medium">
          <a className={`${link} max-sm:hidden`} href="#features">Features</a>
          <a className={`${link} max-sm:hidden`} href="#privacy">Privacy</a>
          <a className="ml-2 rounded-full bg-ink px-5 py-2.5 font-semibold text-ground transition-colors hover:bg-moon hover:text-night" href="#download">Download</a>
        </nav>
      </div>
    </header>
  )
}

function Hero() {
  const wait = (seconds: number) => ({ '--wait': `${seconds}s` }) as React.CSSProperties
  return (
    <section className="overflow-clip pt-[clamp(2.5rem,6vw,5rem)] text-center">
      <div className={wide}>
        <h1 className="arrive mx-auto max-w-[16ch] text-balance text-[clamp(2.6rem,7.2vw,5.75rem)] font-bold leading-[1] tracking-[-0.04em]">
          Your Android phone, on your Mac
        </h1>
        <p className="arrive mx-auto mt-6 max-w-[42ch] text-pretty text-[clamp(1.1rem,2vw,1.35rem)] leading-normal text-soft" style={wait(.08)}>
          Take calls, answer texts and move files between them, without picking up your phone.
        </p>
        <div className="arrive mt-8 flex flex-wrap justify-center gap-3" style={wait(.16)}>
          <a href="#download" className={`${pill} bg-ink text-ground hover:bg-moon hover:text-night`}>Download</a>
          <a href="#features" className={`${pill} ring-[1.5px] ring-inset ring-ink/25 hover:bg-ink/8`}>See what it does</a>
        </div>
        <div className="relative mt-[clamp(2.5rem,6vw,4.5rem)] h-[62vw] md:h-[50vw] md:max-h-[610px]">
          <div aria-hidden="true" className="glow arrive absolute -inset-x-[10%] -top-[18%] h-[120%]" />
          <div className="arrive absolute -left-[14%] top-[6%] w-full md:left-[3%] md:w-[79%]" style={wait(.2)}>
            <picture>
              <source srcSet="./img/mac-dark.webp" media="(prefers-color-scheme: dark)" />
              <img
                src="./img/mac-light.webp" width={1720} height={1160}
                alt="Relay on a Mac: the phone is connected, with buttons to send files, copy, send a link, ring the phone and turn on Do Not Disturb"
                className="h-auto w-full rounded-[clamp(8px,1.2vw,14px)] shadow-[0_30px_70px_-10px_#0008,0_0_0_1px_var(--line)]" />
            </picture>
          </div>
          <div className="arrive absolute right-0 top-[14%] w-[36%] md:right-[3%] md:top-[18%] md:w-[24.5%]" style={wait(.34)}>
            <picture>
              <source srcSet="./img/phone-dark.webp" media="(prefers-color-scheme: dark)" />
              <img
                src="./img/phone-light.webp" width={720} height={1618}
                alt="Relay on a phone: connected to a Mac, with buttons to send photos and files, scan, copy and ring"
                className="h-auto w-full rounded-[clamp(16px,3vw,38px)] border-[clamp(4px,.7vw,8px)] border-black shadow-[0_30px_70px_-10px_#000a,0_0_0_1px_#fff3]" />
            </picture>
          </div>
        </div>
      </div>
    </section>
  )
}

const features: { title: string; text: string; points: string[]; demo: () => React.ReactNode; wide?: boolean }[] = [
  {
    title: 'Calls', text: 'Answer on your Mac and talk through its microphone and speakers.', demo: CallDemo, wide: true,
    points: ['Hold, mute and keypad', 'Dial from your contacts', 'Recent and missed calls'],
  },
  {
    title: 'Texts and notifications', text: 'Reply from your Mac, and copy login codes as they arrive.', demo: MessageDemo,
    points: ['Choose which apps show up', 'Quiet for apps already open on your Mac', 'Do Not Disturb from the Mac'],
  },
  {
    title: 'Copy and paste', text: 'Copy on one, paste on the other. Links open by themselves.', demo: CopyDemo,
    points: ['Works in both directions', 'Scan a QR code and send it over', 'Skips what’s marked as sensitive'],
  },
  {
    title: 'Files and pictures', text: 'Look through your phone’s folders, or drop a file on Relay to send it.', demo: FilesDemo, wide: true,
    points: ['Press space for a preview', 'New screenshots pop up, ready to drag', 'Scan paper into a PDF'],
  },
  {
    title: 'Find it, check it', text: 'Ring a phone that’s hiding in the sofa, even on silent.', demo: FindDemo, wide: true,
    points: ['Ring the Mac from the phone', 'Battery, with a warning at 20%', 'Pause and skip the phone’s music'],
  },
  {
    title: 'Away from home', text: 'Left your phone at home? Most of Relay keeps working over the internet.', demo: AwayDemo,
    points: [],
  },
]

function Features() {
  return (
    <section id="features" className="bg-sheet py-[clamp(4rem,9vw,8rem)]">
      <div className={wide}>
        <h2 className={title}>Everything you’d pick it up for</h2>
        <p className="mt-4 text-lg text-soft">These are small working versions. Go ahead and press things.</p>
        <div className="mt-12 grid gap-4 md:grid-cols-5">
          {features.map(({ title, text, points, demo: Demo, wide }) => (
            <article key={title} className={`flex flex-col overflow-clip rounded-[28px] bg-ground ${wide ? 'md:col-span-3' : 'md:col-span-2'}`}>
              <div className="fixed-text grid min-h-[290px] flex-1 place-items-center p-6 sm:p-8"><Demo /></div>
              <div className="p-6 pt-0 sm:p-8 sm:pt-0">
                <h3 className="text-2xl font-bold tracking-[-0.02em]">{title}</h3>
                <p className="mt-1.5 max-w-[46ch] text-pretty text-[17px] text-soft">{text}</p>
                {points.length > 0 && (
                  <ul className="mt-5 flex flex-wrap gap-x-5 gap-y-1.5 border-t border-line pt-4 text-[15px] font-medium">
                    {points.map(point => <li key={point}>{point}</li>)}
                  </ul>
                )}
              </div>
            </article>
          ))}
        </div>
      </div>
    </section>
  )
}

function Privacy() {
  const points = [
    ['No account', 'You pair once, by scanning a code. There’s nothing to sign up for.'],
    ['Encrypted', 'Only your paired Mac can connect to your phone.'],
    ['Nothing stored', 'Away from home it goes through a small server that can’t read it. That’s off until you turn it on.'],
  ]
  return (
    <section id="privacy" className="bg-moon py-[clamp(4rem,8vw,7rem)] text-night">
      <div className={wide}>
        <h2 className={`${title} max-w-[20ch]`}>It stays between your phone and your Mac</h2>
        <dl className="mt-12 grid gap-8 md:grid-cols-3 md:gap-10">
          {points.map(([name, text]) => (
            <div key={name} className="border-t-2 border-night pt-4">
              <dt className="text-2xl font-bold tracking-[-0.02em]">{name}</dt>
              <dd className="mt-2 max-w-[36ch] text-[17px] font-medium">{text}</dd>
            </div>
          ))}
        </dl>
      </div>
    </section>
  )
}

function Download() {
  const both = [
    { name: 'Mac', needs: 'macOS 14 or later', file: downloads.mac },
    { name: 'Android', needs: 'Android 14 or later', file: downloads.android },
  ]
  const steps = [
    ['Install both', 'Relay on your Mac, and Relay on your phone.'],
    ['Scan the code', 'Your Mac shows it, and your phone’s camera reads it.'],
    ['Plug in once', 'A USB cable lets Relay control calls. After that, it’s all over Wi-Fi.'],
  ]
  return (
    <section id="download" className="py-[clamp(4rem,9vw,8rem)]">
      <div className={wide}>
        <h2 className={title}>Get Relay on both</h2>
        <div className="mt-10 grid gap-4 sm:grid-cols-2">
          {both.map(({ name, needs, file }) => (
            <div key={name} className="flex flex-wrap items-center justify-between gap-5 rounded-[28px] bg-sheet p-7 sm:p-9">
              <div>
                <h3 className="text-3xl font-bold tracking-[-0.02em]">{name}</h3>
                <p className="mt-1 text-soft">{needs}</p>
              </div>
              {file
                ? <a href={file} className={`${pill} bg-ink text-ground hover:bg-moon hover:text-night`}>Download<span className="sr-only"> for {name}</span></a>
                : <span className={`${pill} bg-ink/8 text-soft`}>Coming soon</span>}
            </div>
          ))}
        </div>
        <ol className="mt-14 grid gap-8 md:grid-cols-3 md:gap-10">
          {steps.map(([name, text]) => (
            <li key={name} className="border-t border-line pt-4">
              <h3 className="text-xl font-bold">{name}</h3>
              <p className="mt-1 max-w-[36ch] text-soft">{text}</p>
            </li>
          ))}
        </ol>
        <p className="mt-12 max-w-[80ch] text-[15px] text-soft">
          Talking through your Mac and automatic copying from the phone need the cable, or Wireless debugging, once after each
          phone restart. So far Relay has been tested on a Pixel 10a.
        </p>
      </div>
    </section>
  )
}
