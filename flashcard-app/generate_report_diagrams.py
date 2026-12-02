from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.gcp.database import SQL
from diagrams.gcp.network import LoadBalancing
from diagrams.generic.blank import Blank
from diagrams.k8s.compute import Pod
from diagrams.k8s.network import Service
from diagrams.onprem.client import User, Users
from diagrams.onprem.compute import Server
from diagrams.onprem.network import Nginx
from diagrams.programming.framework import Fastapi, React

ROOT = Path(__file__).resolve().parent.parent
OUTPUT_DIR = ROOT / "docs" / "report-diagrams"

GRAPH_ATTR = {
    "fontsize": "20",
    "pad": "0.5",
    "nodesep": "0.75",
    "ranksep": "0.95",
    "splines": "ortho",
    "fontname": "Helvetica",
    "labelloc": "t",
    "labeljust": "c",
    "bgcolor": "white",
}

NODE_ATTR = {
    "fontname": "Helvetica",
    "fontsize": "12",
}

EDGE_ATTR = {
    "fontname": "Helvetica",
    "fontsize": "11",
}


def output_path(name: str) -> str:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    return str(OUTPUT_DIR / name)



def runtime_application_architecture() -> None:
    with Diagram(
        "Application Runtime Architecture",
        filename=output_path("01-application-runtime-architecture"),
        show=False,
        direction="LR",
        outformat="png",
        graph_attr=GRAPH_ATTR,
        node_attr=NODE_ATTR,
        edge_attr=EDGE_ATTR,
    ):
        browser = User("Browser")
        google = Server("Google OAuth 2.0")
        cloud_sql = SQL("Cloud SQL\nPostgreSQL 15")

        with Cluster("Single web pod / single Docker image"):
            nginx = Nginx("Nginx\nport 80")
            spa = React("React SPA\n/app/static")
            fastapi = Fastapi("FastAPI\nuvicorn :8000")
            session = Blank("HTTP-only\nJWT session")

        browser >> Edge(label="GET / and /assets/*", color="darkgreen") >> nginx >> Edge(
            label="serves static bundle", color="darkgreen"
        ) >> spa
        browser >> Edge(label="POST /auth/google and GET /api/*", color="darkblue") >> nginx
        nginx >> Edge(label="proxy_pass", color="darkblue") >> fastapi
        fastapi >> Edge(label="verify Google credential", color="firebrick") >> google
        fastapi >> Edge(label="set cookie", color="purple") >> session
        browser >> Edge(label="browser stores cookie", color="purple", style="dashed") >> session
        fastapi >> Edge(label="read-only SELECT qcards", color="black") >> cloud_sql



def production_topology() -> None:
    with Diagram(
        "Production GKE Topology",
        filename=output_path("02-production-gke-topology"),
        show=False,
        direction="TB",
        outformat="png",
        graph_attr=GRAPH_ATTR,
        node_attr=NODE_ATTR,
        edge_attr=EDGE_ATTR,
    ):
        users = Users("External users")
        load_balancer = LoadBalancing("GCP external\nLoad Balancer")
        cloud_sql = SQL("Cloud SQL\nPostgreSQL 15")
        workload_identity = Blank("Workload Identity\nKSA -> GSA")

        with Cluster("GKE cluster (production)"):
            web_service = Service("prod-web-service\nport 80")
            db_service = Service("prod-db-service\nport 5432")

            with Cluster("Node A"):
                web_pod_1 = Pod("prod-web pod 1\nNginx + uvicorn")

            with Cluster("Node B"):
                web_pod_2 = Pod("prod-web pod 2\nNginx + uvicorn")

            with Cluster("Node C"):
                db_proxy_pod = Pod("prod-db pod\nCloud SQL Auth Proxy")

        users >> Edge(label="HTTP :80", color="darkgreen") >> load_balancer
        load_balancer >> Edge(label="forwards to web service", color="darkgreen") >> web_service
        web_service >> Edge(label="load balances requests", color="darkblue") >> [web_pod_1, web_pod_2]
        [web_pod_1, web_pod_2] >> Edge(
            label="DATABASE_URL -> prod-db-service:5432", color="black"
        ) >> db_service
        db_service >> db_proxy_pod
        workload_identity >> Edge(label="Cloud SQL auth", style="dashed", color="firebrick") >> db_proxy_pod
        db_proxy_pod >> Edge(label="secure Postgres connection", color="firebrick") >> cloud_sql



def development_topology() -> None:
    with Diagram(
        "Development GKE Topology",
        filename=output_path("03-development-gke-topology"),
        show=False,
        direction="LR",
        outformat="png",
        graph_attr=GRAPH_ATTR,
        node_attr=NODE_ATTR,
        edge_attr=EDGE_ATTR,
    ):
        developer = User("Developer")
        cloud_sql = SQL("Cloud SQL\nPostgreSQL 15")

        with Cluster("GKE cluster (development)"):
            web_service = LoadBalancing("dev-web-service\nLoadBalancer")
            db_service = Service("dev-db-service\nClusterIP")

            with Cluster("Single web replica"):
                web_pod = Pod("dev-web pod\nNginx + uvicorn")

            with Cluster("Dedicated db proxy pod"):
                db_proxy_pod = Pod("dev-db pod\nCloud SQL Auth Proxy")

        developer >> Edge(label="HTTP :80", color="darkgreen") >> web_service >> web_pod
        web_pod >> Edge(label="DATABASE_URL -> dev-db-service:5432", color="black") >> db_service >> db_proxy_pod
        db_proxy_pod >> Edge(label="secure Postgres connection", color="firebrick") >> cloud_sql



def high_availability_mechanisms() -> None:
    with Diagram(
        "Production High-Availability Mechanisms",
        filename=output_path("05-production-high-availability-mechanisms"),
        show=False,
        direction="TB",
        outformat="png",
        graph_attr=GRAPH_ATTR,
        node_attr=NODE_ATTR,
        edge_attr=EDGE_ATTR,
    ):
        users = Users("User traffic")
        load_balancer = LoadBalancing("External load balancer")
        health = Blank("/api/health\nprobe + demo endpoint")
        rollout = Blank("RollingUpdate\nmaxSurge=0\nmaxUnavailable=1")

        with Cluster("Three-node production placement"):
            with Cluster("Node A"):
                web_pod_1 = Pod("prod-web pod 1")

            with Cluster("Node B"):
                web_pod_2 = Pod("prod-web pod 2")

            with Cluster("Node C"):
                db_proxy_pod = Pod("prod-db pod")

        users >> Edge(label="concurrent requests", color="darkgreen") >> load_balancer
        load_balancer >> Edge(label="round-robin distribution", color="darkblue") >> [web_pod_1, web_pod_2]
        [web_pod_1, web_pod_2] >> Edge(label="readiness/liveness", style="dashed", color="purple") >> health
        rollout >> Edge(label="restart one web pod at a time", color="firebrick") >> web_pod_1
        rollout >> Edge(label="other web pod keeps serving", color="firebrick") >> web_pod_2
        [web_pod_1, web_pod_2] >> Edge(label="anti-affinity keeps pods apart", style="dashed", color="brown") >> db_proxy_pod



def authentication_and_data_flow() -> None:
    with Diagram(
        "Authentication and Protected Data Flow",
        filename=output_path("04-authentication-and-data-flow"),
        show=False,
        direction="LR",
        outformat="png",
        graph_attr=GRAPH_ATTR,
        node_attr=NODE_ATTR,
        edge_attr=EDGE_ATTR,
    ):
        browser = User("Student browser")
        google = Server("Google Identity\ncredential issuer")
        nginx = Nginx("Nginx")
        fastapi = Fastapi("FastAPI auth + API")
        session = Blank("Session cookie\nJWT, HTTP-only")
        auth_guard = Blank("verify_session_cookie()")
        db_proxy = Server("Cloud SQL Auth Proxy")
        cloud_sql = SQL("qcards table")

        browser >> Edge(label="1. Sign in with Google", color="darkgreen") >> google
        google >> Edge(label="2. Return credential JWT", color="darkgreen") >> browser
        browser >> Edge(label="3. POST /auth/google", color="darkblue") >> nginx >> fastapi
        fastapi >> Edge(label="4. verify_oauth2_token()", color="firebrick") >> google
        fastapi >> Edge(label="5. Set-Cookie", color="purple") >> session
        browser >> Edge(label="6. GET /api/cards with cookie", color="purple", style="dashed") >> nginx
        nginx >> Edge(label="proxy_pass", color="darkblue") >> fastapi
        fastapi >> Edge(label="7. validate JWT", color="black") >> auth_guard
        auth_guard >> Edge(label="8. query through proxy", color="black") >> db_proxy
        db_proxy >> Edge(label="9. SELECT from qcards", color="black") >> cloud_sql



def main() -> None:
    runtime_application_architecture()
    production_topology()
    development_topology()
    authentication_and_data_flow()
    high_availability_mechanisms()
    print(f"Rendered diagrams to {OUTPUT_DIR}")


if __name__ == "__main__":
    main()
