# syntax=docker/dockerfile:1
FROM python:3.13-slim
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    TZ=America/Chicago
RUN useradd --create-home --uid 1000 app
WORKDIR /app

# Dependencies first, so this layer is reused until pyproject.toml or the base image changes.
# The base image tag is left unpinned on purpose, so builds pick up its security updates.
# uv installs them (about 3x faster than pip in the emulated amd64 build). It's mounted for this step
# only, so it isn't in the image. Also unpinned on purpose: a new uv release rebuilds this layer once.
# UV_COMPILE_BYTECODE bakes in the .pyc files pip used to make; PYTHONDONTWRITEBYTECODE stops Python
# writing them at run time, so without them every start would recompile.
COPY pyproject.toml ./
RUN --mount=from=ghcr.io/astral-sh/uv:latest,source=/uv,target=/usr/local/bin/uv \
    --mount=type=cache,target=/root/.cache/uv \
    python -c "import tomllib; print('\n'.join(tomllib.load(open('pyproject.toml', 'rb'))['project']['dependencies']))" > /tmp/requirements.txt \
 && UV_COMPILE_BYTECODE=1 uv pip install --system -r /tmp/requirements.txt \
 && rm /tmp/requirements.txt

# Code last: a code change only rebuilds from here.
COPY alembic.ini ./
COPY migrations ./migrations
COPY app ./app
USER app
EXPOSE 8000
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=3)" || exit 1
CMD ["sh", "-c", "alembic upgrade head && exec uvicorn app.main:app --host 0.0.0.0 --port 8000 --proxy-headers --forwarded-allow-ips='*' --timeout-graceful-shutdown 5"]
