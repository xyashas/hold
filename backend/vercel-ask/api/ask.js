/**
 * Hold Cloud — Ask Your Screen streaming proxy for Vercel Edge Runtime.
 *
 * Deployed at `https://hold-vercel-ask.vercel.app/api/ask` with `GEMINI_API_KEY`
 * in Vercel → Project Settings → Environment Variables.
 *
 * Zero npm dependencies. Streams Gemini Flash vision tokens directly to Hold.
 */

export const config = {
  runtime: "edge",
};

// Fastest reliable vision-capable Flash models first so cold starts stay well under Vercel's 25s Edge limit.
const FALLBACK_MODELS = [
  "gemini-3.5-flash-lite",
  "gemini-3.5-flash",
  "gemini-3.8-flash",
  "gemini-3.7-flash",
  "gemini-3.6-flash",
];
const MAX_IMAGE_BASE64_CHARS = 4_500_000; // ~3.3 MB JPEG cap
const MAX_PROMPT_CHARS = 8_000;
const MAX_CONTEXT_CHARS = 12_000;
const RATE_LIMIT_WINDOW_MS = 60 * 60 * 1000; // 1 hour
const RATE_LIMIT_MAX_DEVICE_REQUESTS = 60;
const RATE_LIMIT_MAX_IP_REQUESTS = 120;
const MODEL_COOLDOWN_MS = 90 * 1000; // Skip 429/503/timed-out models briefly so responses stay fast
const TOTAL_UPSTREAM_BUDGET_MS = 21_000; // Always respond before Vercel Edge's 25s cutoff

// Per-isolate soft rate-limit buckets & model cooldown map.
const deviceBuckets = new Map();
const ipBuckets = new Map();
const cooledUntil = new Map();

function pruneBuckets(map, now) {
  if (map.size < 250) return;
  for (const [k, entry] of map.entries()) {
    if (now > entry.resetAt) map.delete(k);
  }
}

function checkRateLimit(map, key, maxRequests) {
  const now = Date.now();
  pruneBuckets(map, now);
  const entry = map.get(key);
  if (!entry || now > entry.resetAt) {
    map.set(key, { count: 1, resetAt: now + RATE_LIMIT_WINDOW_MS });
    return { allowed: true };
  }
  if (entry.count >= maxRequests) {
    return { allowed: false, retryAfterSec: Math.max(1, Math.ceil((entry.resetAt - now) / 1000)) };
  }
  entry.count += 1;
  return { allowed: true };
}

function jsonError(status, message, extraHeaders = {}) {
  return new Response(JSON.stringify({ error: message }), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Access-Control-Allow-Origin": "*",
      ...extraHeaders,
    },
  });
}

function clamp(str, max) {
  if (typeof str !== "string") return "";
  const trimmed = str.trim();
  return trimmed.length > max ? trimmed.slice(0, max) : trimmed;
}

export default async function handler(req) {
  if (req.method === "OPTIONS") {
    return new Response(null, {
      status: 204,
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Access-Control-Allow-Headers": "Content-Type, X-Hold-Device",
      },
    });
  }

  if (req.method !== "POST") {
    return jsonError(405, "Method not allowed");
  }

  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) {
    return jsonError(500, "Ask server is missing GEMINI_API_KEY configuration.");
  }

  const clientIP =
    req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ||
    req.headers.get("x-real-ip")?.trim() ||
    "unknown-ip";
  const rawDevice = req.headers.get("x-hold-device")?.trim() || "";
  const deviceId = rawDevice ? rawDevice.slice(0, 64) : clientIP;

  const deviceLimit = checkRateLimit(deviceBuckets, deviceId, RATE_LIMIT_MAX_DEVICE_REQUESTS);
  const ipLimit = checkRateLimit(ipBuckets, clientIP, RATE_LIMIT_MAX_IP_REQUESTS);
  if (!deviceLimit.allowed || !ipLimit.allowed) {
    const retryAfter = Math.max(deviceLimit.retryAfterSec || 0, ipLimit.retryAfterSec || 0) || 60;
    return jsonError(
      429,
      "Hourly Ask limit reached on this device. Try again shortly, or switch to Local Ollama in Hold Settings.",
      { "Retry-After": String(retryAfter) }
    );
  }

  let body;
  try {
    body = await req.json();
  } catch {
    return jsonError(400, "Invalid JSON body.");
  }

  const prompt = clamp(body?.prompt, MAX_PROMPT_CHARS);
  if (!prompt) {
    return jsonError(400, "Prompt is required.");
  }

  const systemPrompt =
    clamp(body?.systemPrompt, 4_000) ||
    "You are Hold Ask, a concise, sharp Mac assistant. Start immediately with the answer.";

  const imageBase64 = typeof body?.imageBase64 === "string" ? body.imageBase64 : "";
  if (imageBase64.length > MAX_IMAGE_BASE64_CHARS) {
    return jsonError(413, "Captured screenshot is too large.");
  }
  const imageMimeType =
    body?.imageMimeType === "image/png" || body?.imageMimeType === "image/webp"
      ? body.imageMimeType
      : "image/jpeg";

  // Build Gemini multi-turn contents array.
  const contents = [];
  if (Array.isArray(body?.history)) {
    for (const turn of body.history.slice(-8)) {
      const text = clamp(turn?.text, 6_000);
      if (!text) continue;
      contents.push({
        role: turn?.role === "assistant" ? "model" : "user",
        parts: [{ text }],
      });
    }
  }

  const ctx = body?.context && typeof body.context === "object" ? body.context : {};
  const userTextParts = [];
  const appName = clamp(ctx.appName, 160);
  const windowTitle = clamp(ctx.windowTitle, 300);
  const selectedText = clamp(ctx.selectedText, MAX_CONTEXT_CHARS);
  const clipboardText = clamp(ctx.clipboardText, MAX_CONTEXT_CHARS);

  if (appName || windowTitle) {
    userTextParts.push(`Active window: ${[appName, windowTitle].filter(Boolean).join(" — ")}`);
  }
  if (selectedText) {
    userTextParts.push(`Selected text:\n"""\n${selectedText}\n"""`);
  }
  if (clipboardText) {
    userTextParts.push(`Clipboard:\n"""\n${clipboardText}\n"""`);
  }
  userTextParts.push(prompt);

  const currentParts = [{ text: userTextParts.join("\n\n") }];
  if (imageBase64) {
    currentParts.push({
      inline_data: {
        mime_type: imageMimeType,
        data: imageBase64,
      },
    });
  }
  contents.push({ role: "user", parts: currentParts });

  const baseModels = process.env.GEMINI_MODEL
    ? [process.env.GEMINI_MODEL, ...FALLBACK_MODELS.filter((m) => m !== process.env.GEMINI_MODEL)]
    : FALLBACK_MODELS;

  // Put healthy models first, cooled (recently 429/503) models at the end.
  const now = Date.now();
  const modelsToTry = [
    ...baseModels.filter((m) => (cooledUntil.get(m) || 0) <= now),
    ...baseModels.filter((m) => (cooledUntil.get(m) || 0) > now),
  ];

  const requestPayload = JSON.stringify({
    system_instruction: { parts: [{ text: systemPrompt }] },
    contents,
    generationConfig: {
      temperature: 0.35,
      maxOutputTokens: 1500,
    },
  });

  let upstream = null;
  let usedModel = "";
  let lastStatus = 502;
  let lastErrText = "";
  const attemptTrace = [];

  const requestStartedAt = Date.now();

  for (let i = 0; i < modelsToTry.length; i++) {
    const remainingBudget = TOTAL_UPSTREAM_BUDGET_MS - (Date.now() - requestStartedAt);
    if (remainingBudget < 2000) break;

    const model = modelsToTry[i];
    const desiredTimeout = i === 0 ? 11_000 : 3_500;
    const timeoutMs = Math.min(desiredTimeout, remainingBudget);
    const geminiURL = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(
      model
    )}:streamGenerateContent?alt=sse&key=${encodeURIComponent(apiKey)}`;

    let res;
    try {
      res = await fetch(geminiURL, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: requestPayload,
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      lastStatus = 503;
      lastErrText = `Model ${model} timed out`;
      attemptTrace.push(`${model}:timeout`);
      cooledUntil.set(model, Date.now() + MODEL_COOLDOWN_MS);
      continue;
    }

    if (res.ok && res.body) {
      upstream = res;
      usedModel = model;
      cooledUntil.delete(model);
      break;
    }

    lastStatus = res.status;
    lastErrText = await res.text().catch(() => "");
    attemptTrace.push(`${model}:${res.status}`);

    // Fail over across models on rate limit (429), high demand (503), or deprecation (404).
    if (res.status === 429 || res.status === 503 || res.status === 404) {
      cooledUntil.set(model, Date.now() + (res.status === 404 ? 10 * 60 * 1000 : MODEL_COOLDOWN_MS));
      continue;
    }
    break;
  }

  if (!upstream || !upstream.body) {
    const status = lastStatus === 429 ? 429 : 502;
    return jsonError(
      status,
      status === 429
        ? "Hold Cloud's Gemini API key hit its free-tier rate limit. Wait a minute, add billing in Google AI Studio, or switch to Local Ollama in Settings."
        : lastStatus === 503
        ? "Hold Cloud is briefly busy. Please try again in a few seconds."
        : `Upstream AI error (${lastStatus}). ${lastErrText.slice(0, 180)}`,
      { "X-Hold-Ask-Debug": attemptTrace.join(",") }
    );
  }

  const encoder = new TextEncoder();
  const decoder = new TextDecoder();

  const stream = new ReadableStream({
    async start(controller) {
      const reader = upstream.body.getReader();
      let buffer = "";

      try {
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          buffer += decoder.decode(value, { stream: true });

          const lines = buffer.split("\n");
          buffer = lines.pop() || "";

          for (const rawLine of lines) {
            const line = rawLine.trim();
            if (!line.startsWith("data:")) continue;
            const payload = line.slice(5).trim();
            if (!payload || payload === "[DONE]") continue;

            try {
              const parsed = JSON.parse(payload);
              const parts = parsed?.candidates?.[0]?.content?.parts;
              if (Array.isArray(parts)) {
                const delta = parts
                  .map((p) => (typeof p?.text === "string" ? p.text : ""))
                  .join("");
                if (delta) {
                  controller.enqueue(
                    encoder.encode(`data: ${JSON.stringify({ delta })}\n\n`)
                  );
                }
              }
            } catch {
              // Ignore partial or heartbeat JSON lines.
            }
          }
        }

        controller.enqueue(encoder.encode("data: [DONE]\n\n"));
        controller.close();
      } catch (err) {
        controller.enqueue(
          encoder.encode(
            `data: ${JSON.stringify({ error: err?.message || "Stream interrupted" })}\n\n`
          )
        );
        controller.close();
      }
    },
  });

  return new Response(stream, {
    status: 200,
    headers: {
      "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-cache, no-transform",
      "Access-Control-Allow-Origin": "*",
      "X-Hold-Ask-Model": usedModel,
    },
  });
}
