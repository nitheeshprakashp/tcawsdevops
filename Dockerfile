
# Stage 1: Build dependencies
FROM python:3.12-slim-trixie AS builder

WORKDIR /build

COPY requirements.txt .
RUN pip wheel --no-cache-dir --wheel-dir /wheels -r requirements.txt

# Stage 2: Production runtime
FROM python:3.12-slim-trixie AS runtime

ARG APP_VERSION=unknown

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    APP_VERSION=${APP_VERSION}

WORKDIR /app

COPY --from=builder /wheels /wheels
COPY requirements.txt .

RUN pip install --no-cache-dir --no-index \
    --find-links=/wheels -r requirements.txt \
    && rm -rf /wheels

RUN groupadd --system --gid 10001 appuser \
    && useradd --system --uid 10001 \
       --gid appuser --home-dir /app appuser

COPY --chown=appuser:appuser . .

USER appuser

EXPOSE 8000

ENTRYPOINT ["gunicorn"]
CMD ["--workers", "2", "--bind", "0.0.0.0:8000", "--worker-tmp-dir", "/tmp", "techcake_site.wsgi:application"]
