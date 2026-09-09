FROM node:22-alpine AS build

RUN apk add --no-cache openssl

WORKDIR /app

COPY package.json package-lock.json ./
COPY backend/package.json backend/package.json
RUN npm ci

COPY backend backend
RUN DIRECT_URL=postgresql://localhost:5432/uber \
  npx prisma generate --schema=backend/prisma/schema.prisma \
  && npm run build --workspace=backend

FROM node:22-alpine AS runtime

RUN apk add --no-cache openssl

ENV NODE_ENV=production
WORKDIR /app

COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/backend/node_modules ./backend/node_modules
COPY --from=build /app/backend/dist ./backend/dist
COPY --from=build /app/backend/prisma ./backend/prisma
COPY --from=build /app/backend/package.json ./backend/package.json

RUN mkdir -p /app/logs && chown -R node:node /app

USER node
EXPOSE 3001

CMD ["node", "backend/dist/server.js"]