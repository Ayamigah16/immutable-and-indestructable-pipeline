# syntax=docker/dockerfile:1
# ─── Stage 1: dependency resolution ──────────────────────────────────────────
FROM python:3.12-slim AS builder

WORKDIR /build

# Install build-only tools, then clean up in the same layer to minimise size
RUN apt-get update && apt-get install -y --no-install-recommends \
        gcc \
        libpq-dev \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .

# pip is configured to use CodeArtifact via PIP_INDEX_URL env var injected by CI
RUN pip install --upgrade pip --no-cache-dir \
    && pip install --no-cache-dir --prefix=/install -r requirements.txt

# ─── Stage 2: hardened runtime ───────────────────────────────────────────────
FROM python:3.12-slim AS runtime

LABEL org.opencontainers.image.title="fincorp-api" \
      org.opencontainers.image.description="FinCorp API — immutable pipeline demo" \
      org.opencontainers.image.vendor="FinCorp" \
      org.opencontainers.image.licenses="Proprietary"

# Security: run as non-root
RUN groupadd --gid 1001 appgroup \
    && useradd --uid 1001 --gid appgroup --no-create-home --shell /bin/false appuser

WORKDIR /app

# Copy installed packages from builder stage
COPY --from=builder /install /usr/local

# Copy application source
COPY src/ ./src/

# Ensure appuser owns the app directory
RUN chown -R appuser:appgroup /app

USER appuser

# Expose on non-privileged port
EXPOSE 8080

# Health check for container orchestrators
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD python -c "import httpx; httpx.get('http://localhost:8080/health').raise_for_status()"

# Pass BUILD_SHA at build time: docker build --build-arg BUILD_SHA=$(git rev-parse --short HEAD)
ARG BUILD_SHA=unknown
ENV BUILD_SHA=${BUILD_SHA}
ENV APP_ENV=production

CMD ["python", "-m", "uvicorn", "src.main:app", "--host", "0.0.0.0", "--port", "8080", "--workers", "1"]
