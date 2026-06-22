"""
FinCorp API Service — sample application demonstrating the immutable pipeline.
"""

from fastapi import FastAPI, HTTPException
from fastapi.responses import JSONResponse
import uvicorn
import os
import logging

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="FinCorp API",
    description="FinCorp internal services API — immutable pipeline demo",
    version="1.0.0",
)

APP_ENV = os.getenv("APP_ENV", "production")
BUILD_SHA = os.getenv("BUILD_SHA", "unknown")


@app.get("/health", tags=["ops"])
def health_check():
    return {"status": "healthy", "env": APP_ENV, "build": BUILD_SHA}


@app.get("/", tags=["ops"])
def root():
    return {
        "service": "FinCorp API",
        "version": "1.0.0",
        "build": BUILD_SHA,
        "message": "Immutable artifact pipeline — FinCorp",
    }


@app.get("/api/v1/status", tags=["api"])
def api_status():
    logger.info("Status endpoint called")
    return {
        "pipeline": "immutable",
        "registry": "Amazon ECR",
        "scanning": "enabled",
        "tag_immutability": "enabled",
    }


if __name__ == "__main__":
    uvicorn.run("main:app", host="0.0.0.0", port=8080, reload=False)
