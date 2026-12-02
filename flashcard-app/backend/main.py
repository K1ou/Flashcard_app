from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from config import settings
from routers import auth, cards, health

app = FastAPI(title="ECE 9016 Flashcard App")

# CORS — allow Vite dev server in development, restrict in production
if settings.ENV == "production":
    origins = []  # In production, Nginx serves everything from the same origin
else:
    origins = ["http://localhost:5173"]

app.add_middleware(
    CORSMiddleware,
    allow_origins=origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth.router)
app.include_router(cards.router)
app.include_router(health.router)
