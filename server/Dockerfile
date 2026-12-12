# SPDX-License-Identifier: Apache-2.0
# The self-hosted komado server (D-097). Build from the repository root:
#   docker build -f server/Dockerfile -t komado-server .
FROM node:26-bookworm-slim@sha256:4a5807762790d6e489c993634938788d597859e636be4c5219f4f3690119ba2f AS build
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
COPY server/scripts server/scripts
COPY LICENSE NOTICE ./
RUN pnpm --dir server build
# The bundle leaves better-sqlite3 and pg outside; pnpm deploy installs the production
# dependencies with everything they depend on at the versions and hashes in pnpm-lock.yaml.
RUN pnpm --filter @komado/server deploy --prod --ignore-scripts /deploy \
    && mkdir /out && cp server/dist/node.mjs server/dist/THIRD_PARTY_LICENSES.txt LICENSE NOTICE /out/ \
    && cp -R /deploy/node_modules /out/node_modules

FROM node:26-bookworm-slim@sha256:4a5807762790d6e489c993634938788d597859e636be4c5219f4f3690119ba2f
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
