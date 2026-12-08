# Hold Website (`holdformac.vercel.app`)

Interactive landing page for **Hold for Mac** featuring:
- Photorealistic 3D Three.js + CSS3D MacBook Pro scroll story + above-the-fold CTAs
- Live playable **MacBook Notch Playground** (Save & Clear window suction + Restore, Fit for Discord live compression, Ask Your Screen token streaming + Slack inline Replace, Zoom Screen Share invisibility toggle)
- "Five paid Mac apps. One notch." value consolidation breakdown
- Interactive **Fit** and **Ask Your Screen** flagship cards, 8-card launch grid, symmetrical 5-card roadmap, and 3-card privacy strip

## Deploying to `holdformac.vercel.app`

### Fastest Way (Keeps your existing `/api/join.js` waitlist database 100% intact)
1. Open your existing `holdformac.vercel.app` project folder (the one containing `api/join.js`).
2. Copy **`website/index.html`** from this repo and replace the existing `index.html` in that folder.
3. Deploy:
   - If connected to GitHub: `git add index.html && git commit -m "Upgrade Hold landing page" && git push`
   - Or via Vercel CLI: `npx vercel --prod`

### Alternative: Deploy directly from this repo's `website/` folder
1. Copy your existing `api/join.js` into `website/api/join.js`.
2. In Vercel Dashboard → `holdformac` project → **Settings → General → Root Directory**, set to `website` (connected to `xyashas/hold`).
3. Every `git push` to `main` automatically deploys `holdformac.vercel.app`.
