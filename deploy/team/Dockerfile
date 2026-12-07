# syntax=docker/dockerfile:1
#
# Team deployment image for the patched Basic Memory (deploy/team-server).
# Build from the repository root:
#   docker build -f deploy/team/Dockerfile -t basic-memory-team:local .
#
# Differs from the upstream image in three ways:
#   1. --no-dev: drops pyright/pytest/ty from the runtime (about 80 MB).
#   2. State lives under /data/state (config, SQLite, fastembed cache).
#   3. The entrypoint registers the shared project before starting the server.

FROM python:3.12-slim-bookworm

ARG UID=1000
ARG GID=1000

# FastMCP 4 requires system trust; keep the same CA floor as the upstream image.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && dpkg --compare-versions "$(dpkg-query -W -f='${Version}' ca-certificates)" ge '20250419~deb12u2' \
    && rm -rf /var/lib/apt/lists/*

COPY --from=ghcr.io/astral-sh/uv:0.13.5 /uv /uvx /bin/

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    UV_PYTHON_INSTALL_DIR=/python \
    UV_PYTHON_PREFERENCE=only-managed

RUN (getent group ${GID} || groupadd --gid ${GID} appgroup) \
    && useradd --uid ${UID} --gid ${GID} --create-home --shell /bin/bash appuser

WORKDIR /app
COPY . /app

# --no-dev keeps pyright, pytest, ruff and ty out of the runtime image.
RUN uv python install 3.13 \
    && uv sync --locked --no-dev --python 3.13 \
    && chown -R appuser:${GID} /app

ENV BASIC_MEMORY_CONFIG_DIR=/data/state \
    BASIC_MEMORY_TEAM_PROJECT=team \
    BASIC_MEMORY_TEAM_NOTES=/data/notes \
    PATH="/app/.venv/bin:$PATH"

RUN mkdir -p /data/notes /data/state \
    && chown -R appuser:${GID} /data \
    && chmod 700 /data/state

COPY --chown=appuser:${GID} deploy/team/entrypoint.sh /usr/local/bin/team-entrypoint.sh
RUN chmod 755 /usr/local/bin/team-entrypoint.sh

USER appuser
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=10s --start-period=30s --retries=3 \
    CMD python -c "import os, socket; socket.create_connection(('127.0.0.1', int(os.environ.get('BASIC_MEMORY_MCP_PORT', '8000'))), 3).close()"

ENTRYPOINT ["/usr/local/bin/team-entrypoint.sh"]
