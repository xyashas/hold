// POST /api/join { email, ref, company } -> saves one waitlist signup into your Google Sheet
// (env: SHEET_WEBHOOK = the Apps Script web-app URL, SHEET_SECRET = the secret in the script)
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,24}$/;

module.exports = async (req, res) => {
  if (req.method !== 'POST') return res.status(405).json({ ok: false });
  let body = req.body || {};
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch { body = {}; } }
  if (body.company) return res.status(200).json({ ok: true }); // honeypot: pretend success for bots
  const email = String(body.email || '').trim().toLowerCase();
  if (!EMAIL.test(email)) return res.status(400).json({ ok: false, error: 'Please enter a valid email.' });
  const ref = String(body.ref || 'direct').slice(0, 60).replace(/[^\w.\-:/]/g, '');
  const url = process.env.SHEET_WEBHOOK, secret = process.env.SHEET_SECRET;
  if (!url || !secret) return res.status(503).json({ ok: false, error: 'Signups open very soon. Please try again later.' });
  try {
    const r = await fetch(url, {
      method: 'POST',
      redirect: 'follow',
      headers: { 'Content-Type': 'text/plain' },
      body: JSON.stringify({ secret, email, ref, country: req.headers['x-vercel-ip-country'] || '' }),
    });
    const out = await r.json();
    if (!out.ok) throw new Error(out.error || 'sheet');
    return res.status(200).json({ ok: true, new: out.new });
  } catch (e) {
    console.error('join failed', e.message);
    return res.status(500).json({ ok: false, error: 'Something went wrong. Please try again in a moment.' });
  }
};
