import socket
from datetime import datetime, timezone
from fastapi import APIRouter

router = APIRouter()


@router.get("/api/health")
def health():
    """
    Health check endpoint.
    Uses:
        - load balancer demo
        - Kubernetes for liveness and readiness probes

    Returns:
        Dictionary with health status, hostname, and timestamp
    """
    return {
        "status": "ok",
        "hostname": socket.gethostname(),
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }
