# ---- build stage: builds the VuePress 1 static site (never shipped/scanned) ----
# Base images are pinned by digest so that every build of a commit starts from
# the same base layer (see winklink-cicd/security/image-ledger/README.md). The
# runtime stage then runs `apk upgrade`, which only moves OS packages forward
# from that base, so the image OP builds may carry newer packages than the one
# the dev handover scan covered.
# Bump the digests with each release, never remove them:
#   docker buildx imagetools inspect <image:tag> | grep Digest
FROM node:24.22.1-alpine3.23@sha256:4b00b6d1aa138805aace94cc2482808f2b4f01e5e9c9f8cdc0e217fd70600ef9 AS builder
WORKDIR /winklink-doc
COPY package.json package-lock.json ./
RUN npm ci
COPY docs ./docs
RUN npm run docs:build

# ---- runtime stage: serves the static site via express ----
FROM node:24.22.1-alpine3.23@sha256:4b00b6d1aa138805aace94cc2482808f2b4f01e5e9c9f8cdc0e217fd70600ef9 AS runner
WORKDIR /winklink-doc
COPY package.json package-lock.json ./
# Patch OS packages (musl, zlib, ...) fixed after the pinned base digest, then
# drop the package managers bundled with the node image: the server only runs
# `node index.js`, and the npm CLI ships its own node_modules (undici,
# brace-expansion, ...) that image scanners report against this image.
RUN apk upgrade --no-cache \
    && npm ci --omit=dev \
    && npm cache clean --force \
    && rm -rf /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack \
              /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
              /usr/local/bin/yarn /usr/local/bin/yarnpkg /opt/yarn-* /root/.npm
COPY --from=builder /winklink-doc/docs/.vuepress/dist ./docs/.vuepress/dist
COPY index.js ./index.js
# Without this, Express puts stack traces and file paths in error replies.
ENV NODE_ENV=production
USER node
EXPOSE 8085
CMD ["node", "index.js"]
