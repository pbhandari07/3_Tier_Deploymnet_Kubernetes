# Stage 1: Build the React + TypeScript + Vite application
FROM node:20-alpine AS builder

WORKDIR /app

# Install dependencies cleanly using lockfile
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

# Copy application source
COPY . .

# Build-time API configuration (defaults match src/config/api.ts)
ARG VITE_API_BASE_URL=https://api.nextops.live
ARG VITE_COPILOT_API_BASE_URL=https://ai.nextops.live
ENV VITE_API_BASE_URL=${VITE_API_BASE_URL}
ENV VITE_COPILOT_API_BASE_URL=${VITE_COPILOT_API_BASE_URL}

RUN npm run build

# Stage 2: Lightweight, non-root Nginx production runtime
FROM nginxinc/nginx-unprivileged:1.27-alpine AS runtime

# Copy built static assets from builder stage
COPY --from=builder --chown=101:101 /app/dist /usr/share/nginx/html

# Copy custom Nginx configuration (listens on unprivileged port 8080)
COPY --chown=101:101 nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 8080

# Explicit numeric UID for Kubernetes runAsNonRoot enforcement
USER 101

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -qO- http://127.0.0.1:8080/healthz >/dev/null || exit 1

CMD ["nginx", "-g", "daemon off;"]
