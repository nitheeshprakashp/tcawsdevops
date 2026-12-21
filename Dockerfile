# Stage 1: Build dependencies
FROM python:3.12-slim-bookworm AS builder

WORKDIR /build

COPY requirements.txt .

RUN pip wheel --no-cache-dir --wheel-dir /wheels -r requirements.txt


# Stage 2: Production runtime
ARG APP_VERSION=unknown
FROM python:3.12-slim-bookworm AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1
ENV APP_VERSION=${APP_VERSION}

WORKDIR /app

# Install dependencies from pre-built wheels
COPY --from=builder /wheels /wheels
COPY requirements.txt .

RUN pip install --no-cache-dir --no-index \
    --find-links=/wheels -r requirements.txt \
    && rm -rf /wheels

# Create non-root application user
RUN groupadd --system --gid 10001 appuser \
    && useradd --system --uid 10001 \
       --gid appuser --home-dir /app appuser

# Copy application
COPY --chown=appuser:appuser . .
RUN chown appuser:appuser /app

USER appuser

EXPOSE 8000

ENTRYPOINT ["gunicorn"]

CMD ["--workers", "2", "--bind", "0.0.0.0:8000", "techcake_site.wsgi:application"]
