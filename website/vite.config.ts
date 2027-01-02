import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// Relative, so that it works at any address.
export default defineConfig({ base: './', plugins: [react(), tailwindcss()] })
