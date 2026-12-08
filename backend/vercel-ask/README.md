# Hold Cloud — Ask Your Screen Proxy (`/api/ask`)

This zero-dependency Vercel Edge Function powers **Ask Your Screen** out of the box so Hold users never have to paste an API key.

## Deploy on Vercel (`hold-vercel-ask.vercel.app`)

1. Point your Vercel project Root Directory to `backend/vercel-ask`.
2. In Vercel Dashboard → **Project Settings → Environment Variables**, add:
   - `GEMINI_API_KEY` = your Google AI Studio Gemini API key
   - *(Optional)* `GEMINI_MODEL` = override primary model (defaults to fast `gemini-3.5-flash-lite` with automatic failover across active Gemini Flash models)
3. Deploy (`git push` to `main` or `vercel --prod`).

Hold connects to `https://hold-vercel-ask.vercel.app/api/ask` automatically with zero setup for end users.
