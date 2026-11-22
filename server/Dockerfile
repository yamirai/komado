# SPDX-License-Identifier: Apache-2.0
# The self-hosted komado server (D-079). Build from the repository root:
#   docker build -f server/Dockerfile -t komado-server .
FROM node:26-bookworm-slim AS build
WORKDIR /repo
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
# Node 25 and later ship without corepack, so install the pnpm that package.json names.
RUN npm install --global --no-audit --no-fund "$(node -p 'require("./package.json").packageManager')"
COPY spec/package.json spec/
COPY server/package.json server/
RUN pnpm install --frozen-lockfile --filter @komado/server... --ignore-scripts
COPY spec/generated spec/generated
COPY server/src server/src
COPY server/migrations server/migrations
RUN pnpm --dir server build
# Only the packages left outside the bundle, at the versions the lockfile chose.
RUN mkdir /out && cp server/dist/node.mjs /out/ \
    && node -e 'const v = n => require(`/repo/server/node_modules/${n}/package.json`).version; \
      require("fs").writeFileSync("/out/package.json", JSON.stringify({ type: "module", private: true, \
      dependencies: { "better-sqlite3": v("better-sqlite3"), pg: v("pg") } }))' \
    && cd /out && npm install --omit=dev --ignore-scripts --no-audit --no-fund

FROM node:26-bookworm-slim
ENV NODE_ENV=production \
    PORT=8787 \
    SQLITE_PATH=/data/komado.db \
    ASSET_DIR=/data/assets
WORKDIR /app
COPY --from=build /out ./
RUN mkdir /data && chown node:node /data
USER node
VOLUME /data
EXPOSE 8787
# Migrations run at start (spec 6.1).
CMD ["node", "node.mjs"]
