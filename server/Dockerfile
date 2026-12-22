# Build from the repository root:  docker build -f server/Dockerfile .
# The app itself (app/dist) is built before deploying, so the server machine only compiles the small server.
FROM node:20-bookworm-slim AS build
WORKDIR /src
# Some dependencies compile native code when no ready-made binary fits; the tools stay in this stage only.
RUN apt-get update && apt-get install -y --no-install-recommends python3 make g++ && rm -rf /var/lib/apt/lists/*
COPY server/package.json server/package-lock.json server/
RUN cd server && npm ci --no-audit --no-fund
COPY shared shared
COPY server server
RUN cd server && npm run build && npm prune --omit=dev

FROM node:20-bookworm-slim
ENV NODE_ENV=production PORT=8080 BOOKS_DIR=/books DATA_DIR=/data STATIC_DIR=/app/static
WORKDIR /app
COPY --from=build /src/server/package.json ./
COPY --from=build /src/server/node_modules node_modules
COPY --from=build /src/server/dist dist
COPY app/dist static
USER node
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:8080/leer/api/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "dist/server.js"]
