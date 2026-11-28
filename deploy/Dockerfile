FROM node:24-bookworm-slim

WORKDIR /app
COPY .output ./

ENV NITRO_PORT=3000
ENV NITRO_HOST=0.0.0.0
EXPOSE 3000

CMD ["node", ".output/server/index.mjs"]
