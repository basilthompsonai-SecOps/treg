# syntax=docker/dockerfile:1
# Self-hosted treg registry server: the dashboard is built with Node, then served by the Python app.

# --- 1. Build the dashboard (frontend/ -> src/treg/web/dashboard) ---
FROM node:22-bookworm-slim AS dashboard
WORKDIR /src
COPY frontend/package.json frontend/package-lock.json frontend/
RUN npm --prefix frontend ci --include=dev
COPY . .
RUN npm --prefix frontend run build

# --- 2. The Python server ---
FROM python:3.12-slim-bookworm AS app
COPY --from=ghcr.io/astral-sh/uv:0.12.3 /uv /uvx /bin/
ENV UV_LINK_MODE=copy \
    UV_COMPILE_BYTECODE=1 \
    UV_PYTHON_DOWNLOADS=never \
    UV_PROJECT_ENVIRONMENT=/app/.venv \
    PYTHONUNBUFFERED=1
WORKDIR /app

# Dependencies first, so code changes don't reinstall them.
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked --no-dev --extra server --no-install-project

COPY . .
COPY --from=dashboard /src/src/treg/web/dashboard src/treg/web/dashboard
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked --no-dev --extra server

RUN useradd --create-home --uid 10001 treg && mkdir -p /data && chown treg:treg /data
USER treg

ENV PATH=/app/.venv/bin:$PATH \
    PORT=18790 \
    TREG_DATABASE_URL=sqlite+aiosqlite:////data/treg.db
EXPOSE 18790
VOLUME ["/data"]

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD python -c "import os,urllib.request; urllib.request.urlopen(f'http://127.0.0.1:{os.environ.get(\"PORT\",\"18790\")}/meta', timeout=4)"

# Starting the server also runs database migrations.
CMD ["python", "-m", "treg"]
