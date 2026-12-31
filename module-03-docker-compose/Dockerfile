FROM python:3.13-slim AS builder

WORKDIR /build

RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

COPY module-02-python-ops/requirements.txt .
RUN pip install --no-cache-dir --upgrade pip \
    && pip install --no-cache-dir -r requirements.txt \
    && rm -rf /opt/venv/lib/python*/site-packages/pip* /opt/venv/bin/pip*

FROM python:3.13-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH"

WORKDIR /app

# Remove unused packaging tools (and their vendored wheels) from the runtime image.
RUN rm -rf /usr/local/lib/python*/site-packages/pip* \
    /usr/local/lib/python*/ensurepip \
    /usr/local/bin/pip* \
    && useradd --create-home --uid 10001 --shell /bin/bash appuser

COPY --from=builder /opt/venv /opt/venv

COPY --chown=appuser:appuser \
    module-02-python-ops/app.py \
    module-02-python-ops/config_loader.py \
    module-02-python-ops/probe.py \
    module-02-python-ops/targets.yaml \
    ./

USER appuser

EXPOSE 18080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD python -c "import urllib.request, sys; r = urllib.request.urlopen('http://127.0.0.1:18080/health', timeout=3); sys.exit(0 if r.status == 200 else 1)"

CMD ["gunicorn", "--bind", "0.0.0.0:18080", "--workers", "2", "--timeout", "30", "app:app"]
