# examples/cost-optimized-microservice/main.py
# Example FastAPI application with cost-optimized defaults

from fastapi import FastAPI, HTTPException, Depends, Response
from pydantic import BaseModel
import logging
import os
from datetime import datetime

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = FastAPI(
    title="Cost-Optimized Microservice",
    description="Example service with built-in cost optimization",
    version="1.0.0",
)


class QueryRequest(BaseModel):
    query: str
    user_id: str = None


class QueryResponse(BaseModel):
    answer: str
    processing_time_ms: float
    timestamp: str


@app.get("/health")
async def health_check():
    return {"status": "healthy", "timestamp": datetime.utcnow().isoformat()}


@app.post("/query", response_model=QueryResponse)
async def process_query(request: QueryRequest):
    import time

    start = time.time()

    # Simulate processing
    answer = f"Processed: {request.query}"

    processing_time = (time.time() - start) * 1000

    logger.info(
        f"Query processed",
        extra={
            "user_id": request.user_id,
            "query_length": len(request.query),
            "processing_time_ms": processing_time,
        },
    )

    return QueryResponse(
        answer=answer,
        processing_time_ms=round(processing_time, 2),
        timestamp=datetime.utcnow().isoformat(),
    )


@app.get("/metrics")
async def metrics():
    # Expose Prometheus metrics
    from prometheus_client import generate_latest, CONTENT_TYPE_LATEST

    return Response(content=generate_latest(), media_type=CONTENT_TYPE_LATEST)


if __name__ == "__main__":
    import uvicorn

    port = int(os.environ.get("PORT", 8080))
    uvicorn.run(app, host="0.0.0.0", port=port)
