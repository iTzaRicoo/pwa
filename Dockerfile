FROM node:20-alpine
WORKDIR /app
COPY server.js mock-toon.js mock-vier.js ./
COPY public ./public
EXPOSE 8080
CMD ["node","server.js"]
