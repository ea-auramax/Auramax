# ⚡ EA AURAMAX — Licensed Forex Expert Advisor Platform

**ea-auramax.com** is a complete licensing SaaS for MT5 trading robots. Mentors publish
strategies, set a subscription price, and sell **license keys**; clients subscribe, connect
MT5, and activate the EA. The EA is **hard-tied** to the license server — a revoked or
expired subscription stops trading automatically.

```
ea-auramax/
├── ea/                    # The MQL5 Expert Advisor (MT5)
│   ├── AuramaxEA.mq5      #   main entry (inputs, OnInit/OnTick)
│   └── include/           #   LicenseClient / SignalEngine / RiskManager
└── platform/              # The Next.js licensing web platform
    ├── prisma/schema.prisma
    └── src/app/           #   API routes + dashboards
```

---

## 1. The EA (`ea/`)

A single MT5 Expert Advisor with **three profiles** and full **risk + TP/SL lifecycle**.

| Profile | Entry TF | Confirm TF | Behaviour |
|---|---|---|---|
| **SCALP** | M1/M5 | M15 | Short TP, tight SL, conservative min-score 60 |
| **AGGRESSIVE SCALP** | M1/M5 | M5 | More trades, faster entries, min-score 45, wider hours |
| **SWING** | M15/H1 | H1/H4 | Wider SL, larger TP, trend-following, min-score 55 |

**Signal engine** (`SignalEngine.mqh`): multi-timeframe EMA trend (20/50/200), market
structure (swing highs/lows + breakout), RSI momentum, ATR volatility filter, spread
filter, session filter, optional news-lockout, and a normalized **0–100 quality score**
that gates entries by profile.

**Risk manager** (`RiskManager.mqh`): risk-per-trade position sizing (0.25–2%), max daily
loss (1–5%), max drawdown (5–15%), max simultaneous positions, max trades/symbol, max
spread, **emergency kill switch**, and a full TP/SL lifecycle: dynamic SL (fixed / ATR /
RR / previous high-low) → TP by RR → **break-even** at configurable R → **partial close**
at configurable R → **trailing stop** after TP1.

**License client** (`LicenseClient.mqh`): verifies the key against the platform with a
throttled background re-check, and reads the strategy params the server returns.

### Install in MT5
1. Copy `AuramaxEA.mq5` to `MQL5/Experts/` and the `include/` folder to `MQL5/Include/`.
2. **Whitelist the license host** in MT5: *Tools → Options → Expert Advisors → Allow
   WebRequest for listed URL* → add `https://api.ea-auramax.com`.
3. Attach `AuramaxEA` to any supported chart (XAUUSD, GBPUSD, EURUSD, GBPJPY, BTCUSD,
   USDJPY, DE30, USTECm, US30 — works on any symbol).
4. Paste your **license key** into the `InpLicenseKey` input.
5. Compile (F7) and enable AutoTrading.

> The EA reads `riskPerTrade`, `maxDailyLoss`, `maxDrawdown`, `maxPositions`, `tpslMode`,
> `rr`, break-even/partial/trailing values from the license server on activation, so a
> mentor's configured parameters are pushed to the client automatically. The local inputs
> are the fallback defaults.

---

## 2. The Platform (`platform/`)

Next.js 14 + Node API + PostgreSQL (Prisma). Stripe (cards) + crypto (USDT) payments.

**Flow**
- **Mentor**: Create account → create strategy → set price → publish. Sees subscribers + aggregate PnL.
- **Client**: Browse marketplace → choose mentor → pay (Stripe checkout or crypto address) → gets a **license key** → pastes into the EA.
- **EA**: calls `/api/license/verify` → gets `valid` + strategy params → trades → reports closed trades to `/api/telemetry` → dashboards update live.

### Run locally
```bash
cd platform
cp .env.example .env          # edit DATABASE_URL, AUTH_SECRET, Stripe keys
npm install
docker run -d --name auramax-db -e POSTGRES_PASSWORD=postgres -p 5432:5432 postgres:16
npx prisma migrate dev --name init
npx prisma db seed
npm run dev
```
Demo logins (from seed): `mentor@auramax.demo / password123` and `client@auramax.demo / password123`.

### Stripe setup
1. `STRIPE_SECRET_KEY` + `NEXT_PUBLIC_STRIPE_PUBLISHABLE_KEY` from Stripe dashboard.
2. `STRIPE_WEBHOOK_SECRET` from Stripe CLI (`stripe listen --forward-to localhost:3000/api/webhooks/stripe`).
3. For mentor payouts use **Stripe Connect** and store the mentor's `stripeAccountId`.

### Crypto setup
The `/api/subscribe` crypto branch generates a pending payment + deposit address. Wire a
real provider (**NowPayments / Coinbase Commerce / Binance Pay**) whose webhook confirms the
on-chain payment, then activate the subscription + issue the license (mirror the Stripe
webhook flow). `CRYPTO_PROVIDER_SECRET` guards the webhook.

---

## 3. Deploy + point the domain

**Recommended:** a small VPS or Railway/Render + a managed Postgres (Neon/Supabase). The
Dockerfile builds the Next.js app and runs migrations on start.

1. Provision Postgres → set `DATABASE_URL`.
2. Build & run the image (or `npm run build && npm start`).
3. Run migrations: `npx prisma migrate deploy`.
4. Point **ea-auramax.com** at the server (A record → server IP; add a `www` record).
5. Add `api.ea-auramax.com` as a **CNAME/A record** to the same server — this is the host
   the EA whitelists in MT5, so keep it stable and **HTTPS** (Let's Encrypt / Cloudflare).
6. Update the default `InpServerURL` in `AuramaxEA.mq5` to your production URL.

---

## Security notes
- License keys are validated server-side against the **subscription + strategy status** on
  every check; expiry/revocation stops the EA.
- Activation responses are HMAC-signed so keys can't be trivially replayed/shared.
- `AUTH_SECRET` and `LICENSE_HMAC_SECRET` must be long random values.
- Rotate the MT5 WebRequest allowlist carefully — it's the only host the EA talks to.

---

*Legal: automated forex trading carries high risk. Ensure your mentors and clients accept
appropriate risk warnings and that the product complies with applicable financial
regulations in your jurisdiction.*
