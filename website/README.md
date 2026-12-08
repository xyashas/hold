# Hold Website (`holdformac.vercel.app`)

Static marketing site + interactive 3D MacBook Pro scroll story + live interactive **Fit** and **Ask Your Screen** launch demos.

## Updating `holdformac.vercel.app`

- Copy `website/index.html` into your existing `holdformac.vercel.app` Vercel project (replacing the existing `index.html`, keeping your existing `api/join.js`, `assets/`, and `vendor/` intact).
- All waitlist form fields (`POST /api/join` with `{ email, ref, company }`), honeypot, referral tracking, and `assets/` + `vendor/` paths are 100% wire-compatible with the live deployment.
- To preview locally:
  ```bash
  cd website && python3 -m http.server 8765
  ```
  Then open `http://localhost:8765`.
