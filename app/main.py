import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.responses import JSONResponse

from app import auth
from app.routes import conversations, operations

logger = logging.getLogger(__name__)


@asynccontextmanager
async def lifespan(app: FastAPI):
    # Best effort. A JWKS endpoint unreachable at boot must not crash-loop the function:
    # /health — the readiness probe of the Lambda Web Adapter — stays green so that an
    # upstream Cognito outage degrades authentication instead of failing every cold
    # start, while /ready reports the degraded state to the deployment workflow.
    try:
        await auth.warm()
    except Exception:
        logger.warning("JWKS warmup failed, starting degraded", exc_info=True)
    yield
    # shutdown: uvicorn --timeout-graceful-shutdown drains in-flight requests;
    # no signal handler — SIGTERM is handled exclusively by uvicorn.


app = FastAPI(lifespan=lifespan)

app.include_router(conversations.router)
app.include_router(operations.router)


@app.get("/health")
async def health() -> JSONResponse:
    return JSONResponse({"status": "ok"})


@app.get("/ready")
async def ready() -> JSONResponse:
    if await auth.is_ready():
        return JSONResponse({"status": "ready"})
    return JSONResponse({"status": "not_ready"}, status_code=503)
