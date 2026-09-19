FROM node:22-bookworm-slim
WORKDIR /app
ENV NODE_ENV=production
ENV NEXT_TELEMETRY_DISABLED=1
RUN groupadd --system --gid 1001 nodejs && useradd --system --uid 1001 --gid nodejs nextjs
COPY standalone ./
COPY public ./public
COPY static ./.next/static
USER nextjs
EXPOSE 3000
CMD ["node", "server.js"]
