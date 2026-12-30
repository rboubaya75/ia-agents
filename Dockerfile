FROM python:3.13-slim AS builder
WORKDIR /build
RUN apt-get update \
    && apt-get install -y --no-install-recommends gcc libffi-dev \
    && rm -rf /var/lib/apt/lists/*
COPY app/requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

FROM python:3.13-slim
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    AWS_LWA_PORT=8000 \
    AWS_LWA_READINESS_CHECK_PATH=/health \
    AWS_LWA_INVOKE_MODE=response_stream
WORKDIR /app
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl \
    && rm -rf /var/lib/apt/lists/* \
    && adduser --system --uid 1000 --no-create-home appuser
COPY --from=builder /install /usr/local
# AWS Lambda Web Adapter 1.1.0 (V2-ADR-021) : Lambda demarre tout programme present dans
# /opt/extensions, qui relaie alors chaque invocation vers le port HTTP. Hors de Lambda,
# rien ne l'execute et l'image reste un serveur HTTP ordinaire.
COPY --from=public.ecr.aws/awsguru/aws-lambda-adapter:1.1.0@sha256:17cfd08eff1dfea3f6a9a1e9c65fdac80aa4919b6085e746615530f43f57d2f1 \
    /lambda-adapter /opt/extensions/lambda-adapter
COPY app/ ./app/
COPY agents/ ./agents/
USER appuser
EXPOSE 8000
CMD ["uvicorn", "app.main:app", \
     "--host", "0.0.0.0", \
     "--port", "8000", \
     "--timeout-graceful-shutdown", "30"]
