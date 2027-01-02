import { createRoot, hydrateRoot } from 'react-dom/client'
import { App } from './App'
import './style.css'

// No menu for copying or saving the pictures, or for dragging them out. Text and links keep theirs.
for (const event of ['contextmenu', 'dragstart'])
  document.addEventListener(event, e => {
    if (e.target instanceof Element && e.target.closest('img, svg, .fixed-text') && !e.target.closest('input, textarea')) e.preventDefault()
  })

const root = document.getElementById('root')!
// The built page already has its text. The development server's doesn't.
if (root.firstElementChild) hydrateRoot(root, <App />)
else createRoot(root).render(<App />)
