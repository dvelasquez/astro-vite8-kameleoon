FROM node:22-slim AS runner

WORKDIR /app

# Copy only the build output — no node_modules, just like the real monorepo deployment
COPY dist/ ./dist/
COPY public/ ./public/

ENV HOST=0.0.0.0
ENV PORT=4321

EXPOSE 4321

CMD ["node", "./dist/server/entry.mjs"]
