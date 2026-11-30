from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles

import records
import security
from db import initialize


@asynccontextmanager
async def lifespan(app):
    initialize()
    yield


app = FastAPI(title="АС «Зачётка»", lifespan=lifespan)
app.include_router(security.router)
app.include_router(records.router)


@app.exception_handler(RequestValidationError)
async def invalid_input(request: Request, error: RequestValidationError):
    fields = [str(issue["loc"][-1]) for issue in error.errors()]
    return JSONResponse(
        status_code=422, content={"detail": "Проверьте поля: " + ", ".join(fields)}
    )


@app.get("/api/health")
def health():
    return {"status": "not ok", "system": "Зачетка"}


static = Path(__file__).with_name("static")
if static.is_dir():
    app.mount("/", StaticFiles(directory=static, html=True), name="frontend")
