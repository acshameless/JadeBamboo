# JadeBamboo Website (`site/`)

Static landing page for **JadeBamboo (传音符箓)** hosted on Cloudflare Pages (`https://voice.shameless.top`).

## Local Preview

```bash
python3 -m http.server 8788 -d site
```

Open `http://127.0.0.1:8788` (append `?lang=en`, `?lang=zh`, `?lang=ja`, `?lang=ko`, or `?lang=fr` to preview any language without overwriting saved preferences).

## Deployment (Cloudflare Pages)

Requires an authenticated Wrangler session (`npx wrangler login` or `CLOUDFLARE_API_TOKEN` + `CLOUDFLARE_ACCOUNT_ID` environment variables — never commit tokens or `.wrangler/` state):

```bash
npx --yes wrangler pages deploy site --project-name voice-input --branch main
```

Security headers (CSP, HSTS, X-Frame-Options, Permissions-Policy) and immutable asset cache policies are configured in `site/_headers`.
