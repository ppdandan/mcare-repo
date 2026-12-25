# Isolated evaluation website

The `it-evaluation-web` branch is used for December 27 evaluation verification. The separate Cloudflare Worker `m-care-evaluation` must use `wrangler.evaluation.jsonc`; the existing `m-care-web` production Worker remains on its own configuration and deployment branch.

Build with `npm ci && npm --workspace=web run cf:build`, setting `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_ANON_KEY` to the original approved M-Care project’s public client configuration in Cloudflare build variables. Deploy with `npx wrangler deploy --name m-care-evaluation --config=wrangler.evaluation.jsonc`. Do not use a service role key in the frontend. No real patient data should be used in evaluation demonstrations. Verify authorized staff login and role-specific workflows before replacing production.
