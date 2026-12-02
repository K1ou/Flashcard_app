# System Architecture

## Overview
This project deploys a web application with a database backend using Kubernetes on GCP.

## Development Environment
- Single-node Kubernetes cluster
- Two pods:
  - Pod 1: Web server (Nginx) hosting a simple application that reads from a database
  - Pod 2: Database (PostgreSQL)
    
## Production Environment

- Worker Node 1: Web server hosting the application
- Worker Node 2: Web server (replica) for redundancy
- Worker Node 3: Database server

- A LoadBalancer service is configured to distribute traffic between Node 1 and Node 2.

## Load Balancer
- A LoadBalancer service is used to distribute traffic between the two web servers.

## High Availability
- Two web server instances provide redundancy (active-active setup)
- Load balancing ensures traffic distribution and fault tolerance
- The system continues to operate even if one web node fails

## Technologies Used
- GKE (Google Kubernetes Engine)
- Docker
- Kubernetes YAML
- Artifact Registry
- PostgreSQL

## Architecture Diagram
[ECE 9016 Architecture](architecture.png)

