# ── Stage 1: Build ───────────────────────────────────────────────
FROM node:22-slim AS build

RUN corepack enable && corepack prepare pnpm@11.19.0 --activate

WORKDIR /app

# Copy workspace manifests first (better layer caching)
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY apps/api/package.json apps/api/
# Web stub so pnpm doesn't complain about missing workspace packages
COPY apps/web/package.json apps/web/
# Packages stubs (if any)
COPY packages/ packages/

# Install all deps (including devDependencies for the build step)
RUN pnpm install --frozen-lockfile

# Copy Prisma schema & config, then generate the client
COPY prisma/ prisma/
COPY prisma.config.ts tsconfig.base.json ./
RUN pnpm prisma generate --config prisma.config.ts

# Copy API source and compile TypeScript → dist/
COPY apps/api/ apps/api/
RUN pnpm --filter @voicebridge/api build

# Prune to production-only deps
RUN pnpm deploy --filter @voicebridge/api --prod /app/pruned

# ── Stage 2: Production ─────────────────────────────────────────
FROM node:22-slim AS production

RUN apt-get update -qq && apt-get install -y --no-install-recommends openssl && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Copy pruned production node_modules + compiled output
COPY --from=build /app/pruned/node_modules ./node_modules
COPY --from=build /app/apps/api/dist ./dist
# Prisma generated client lives inside dist (compiled from src/generated/)
# but the engine binaries are in node_modules, already included above.

ENV NODE_ENV=production
# Railway injects PORT automatically
EXPOSE ${PORT:-4000}

CMD ["node", "dist/server.js"]
