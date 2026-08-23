# EA Auramax platform - Next.js production image (standalone)
# Debian-based image avoids Prisma engine / OpenSSL issues that occur on Alpine.
# Uses Next.js standalone output for a small app runtime; the Prisma CLI is
# installed separately (only) so `prisma migrate deploy` works at startup.

# ---- deps: install dependencies ----
FROM node:20-slim AS deps
WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm install

# ---- builder: generate Prisma client + build ----
FROM node:20-slim AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .
ENV NEXT_TELEMETRY_DISABLED=1
ENV NODE_OPTIONS="--max-old-space-size=2048"
RUN npx prisma generate
RUN npm run build

# ---- runner: minimal runtime ----
FROM node:20-slim
WORKDIR /app
ENV NODE_ENV=production
ENV NEXT_TELEMETRY_DISABLED=1

# Standalone server output (contains server.js + pruned node_modules with the
# traced @prisma/client and its query-engine binary).
COPY --from=builder /app/.next/standalone ./
# Static assets (CSS/JS/images).
COPY --from=builder /app/.next/static ./.next/static
# Prisma schema + migration files, so migrate deploy creates/updates tables.
COPY --from=builder /app/prisma ./prisma

# Prisma CLI is NOT in the standalone bundle, but `prisma migrate deploy`
# needs it at startup. Install it globally (the app itself uses the pruned
# node_modules, so this doesn't bloat the app image with dev deps).
RUN npm install -g prisma@5

EXPOSE 3000
CMD ["sh", "-c", "prisma migrate deploy && node server.js"]
