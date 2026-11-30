# Hold Cloud — Ask Your Screen Proxy (`/api/ask`)

This tiny zero-dependency Vercel Edge Function powers **Ask Your Screen** out of the box so Hold users never have to paste an API key.

## 3-Step Deploy to `holdformac.vercel.app`

1. Copy `api/ask.js` into the `api/` folder of your `holdformac.vercel.app` Vercel repository (right next to `api/join.js`).
2. In the Vercel Dashboard → **Project Settings → Environment Variables**, add:
   - `GEMINI_API_KEY` = your Google AI Studio Gemini API key
   - *(Optional)* `GEMINI_MODEL` = `gemini-2.5-flash` (default) or `gemini-2.5-flash-lite`
3. Deploy (`git push` or `vercel --prod`).

That's it — Hold connects to `https://holdformac.vercel.app/api/ask` automatically with zero setup for end users.
