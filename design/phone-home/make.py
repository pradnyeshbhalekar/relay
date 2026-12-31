I={ # simple 24px line icons
'photo':'<rect x="3" y="4" width="18" height="16" rx="4"/><circle cx="9" cy="10" r="1.800"/><path d="M4 18l5.500-5 3.500 3 3-2.500 5 4"/>',
'file':'<path d="M7 3h7l5 5v10a3 3 0 0 1-3 3H7a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3zM14 3v5h5"/>',
'clip':'<rect x="5" y="5" width="14" height="16" rx="3"/><path d="M9 5a3 3 0 0 1 6 0zM9 12h6M9 16h4"/>',
'bell':'<path d="M6 16V11a6 6 0 0 1 12 0v5l1.500 2h-15zM10 21h4"/>',
'gear':'<circle cx="12" cy="12" r="3.200"/><path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.600 5.600l2.100 2.100M16.300 16.300l2.100 2.100M18.400 5.600l-2.100 2.100M7.700 16.300l-2.100 2.100"/>',
'up':'<path d="M12 19V5M6 11l6-6 6 6"/>','down':'<path d="M12 5v14M6 13l6 6 6-6"/>'}
ic=lambda n,s=24:f'<svg width="{s}" height="{s}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.900" stroke-linecap="round" stroke-linejoin="round">{I[n]}</svg>'
def link(on):
    w='<path class="wave" d="M118 58h84"/>' if on else '<path class="wait" d="M118 58h84"/>'
    return f'''<svg viewBox="26 0 320 116" width="100%"><g fill="none" stroke="currentColor" stroke-width="3.500" stroke-linejoin="round" stroke-linecap="round">
    <rect x="62" y="18" width="42" height="80" rx="10" fill="rgb(255 255 255/.16)"/><path d="M78 88h10"/><rect x="216" y="28" width="82" height="54" rx="7" fill="rgb(255 255 255/.16)"/><path d="M204 92h106"/>{w}</g>{'<circle cx="160" cy="58" r="6.500" fill="currentColor"/>' if on else ''}</svg>'''
def phone(dark,on):
    tiles=[('photo','Photos','a'),('file','Files','b'),('clip','Clipboard','c'),('bell','Ring Mac','d')]
    t=''.join(f'<div class="t {c}"><b>{ic(n)}</b><span>{x}</span></div>' for n,x,c in tiles)
    rec=[('up','Beach.jpg','Sent to your Mac','1:12'),('down','Invoice.pdf','From your Mac','12:40'),('up','Copied text','Sent to your Mac','12:31')]
    r=''.join(f'<div class="r"><b>{ic(n,20)}</b><div><strong>{x}</strong><em>{y}</em></div><u>{z}</u></div>' for n,x,y,z in rec)
    head='Connected' if on else 'Looking for your Mac'
    sub='MacBook · 82% battery' if on else 'Open Relay on your Mac, on the same Wi-Fi'
    return f'''<div class="p {'dark' if dark else ''} {'' if on else 'off'}"><header><h1>Relay</h1>{ic('gear')}</header><div class="hero">{link(on)}<h2>{head}</h2><p>{sub}</p></div><div class="g">{t}</div><h3>Recent</h3><div class="l">{r}</div></div>'''
open('home.html','w').write('''<!doctype html><meta charset="utf-8"><style>*{box-sizing:border-box}body{margin:0;padding:30px;background:#cfd5e2;display:flex;gap:28px;font-family:Roboto,-apple-system,sans-serif}
.p{width:380px;height:810px;border-radius:44px;padding:38px 20px 20px;background:#F4F6FC;color:#12151d;overflow:hidden}header{display:flex;justify-content:space-between;align-items:center;margin:0 4px 18px}h1{font-size:28px;font-weight:600;margin:0}
.hero{border-radius:32px;padding:22px 22px 24px;color:#fff;background:radial-gradient(120% 120% at 15% 0,#7FB4FF,#2F6BFF 50%,#1746DC);text-align:center}.hero h2{font-size:26px;font-weight:600;margin:12px 0 4px}.hero p{margin:0;font-size:15px;opacity:.92}
.wave{stroke-dasharray:1 10}.wait{stroke-dasharray:1 14;opacity:.6}.off .hero{background:#dfe5f3;color:#2b3550}.g{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin:14px 0 22px}
.t{height:92px;border-radius:26px;padding:14px 16px;display:flex;flex-direction:column;justify-content:space-between;font-size:16px;font-weight:500}.a{background:#DCE7FF;color:#123a9c}.b{background:#D6F3EA;color:#0b5a44}.c{background:#EBE1FF;color:#4c2a9c}.d{background:#FFE6D3;color:#8a3c08}.t b{display:flex}
.off .t{opacity:.45}h3{font-size:16px;font-weight:600;margin:0 4px 8px}.l{background:#fff;border-radius:26px;padding:6px 16px}.r{display:flex;align-items:center;gap:12px;padding:10px 0}.r b{width:38px;height:38px;border-radius:50%;background:#E8EEFF;color:#2F6BFF;display:grid;place-items:center}.r div{flex:1}.r strong{display:block;font-size:15px;font-weight:500}.r em{font-style:normal;font-size:13px;color:#5d6577}.r u{text-decoration:none;font-size:13px;color:#5d6577}
.dark{background:#0E1118;color:#eef1f8}.dark .l{background:#191D28}.dark .r b{background:#22305a;color:#9dbcff}.dark .r em,.dark .r u{color:#a2abbe}.dark .a{background:#1c2d5e;color:#cfdeff}.dark .b{background:#12403a;color:#c0f0e1}.dark .c{background:#35265f;color:#e2d5ff}.dark .d{background:#53300f;color:#ffdcc0}</style>'''+phone(0,1)+phone(1,1)+phone(0,0))
