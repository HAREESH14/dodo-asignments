# syntax=docker/dockerfile:1.7
# python:3.12-slim-bookworm — uses latest patched bookworm release.
# The digest is NOT pinned so that CI rebuilds always pick up the
# latest security patches from Debian. Reproducibility is enforced
# by the pipeline's digest-based image tags + Cosign signatures.
ARG PYTHON_IMAGE=python:3.12-slim-bookworm

FROM ${PYTHON_IMAGE} AS builder
WORKDIR /build
ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1
COPY requirements.txt ./
RUN python -m pip install --prefix=/install --requirement requirements.txt

# The runtime image contains only Python, installed dependencies, and app code.
FROM ${PYTHON_IMAGE} AS runtime
ARG APP_UID=10001
ARG APP_GID=10001
RUN groupadd --gid "${APP_GID}" appuser \
    && useradd --uid "${APP_UID}" --gid appuser --home-dir /app \
       --shell /usr/sbin/nologin --no-create-home appuser
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH=/usr/local/bin:$PATH
COPY --from=builder /install /usr/local
COPY --chown=appuser:appuser app.py ./
USER appuser:appuser
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=2)"]
CMD ["python", "app.py"]
