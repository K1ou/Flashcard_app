from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlalchemy.orm import declarative_base

from config import settings

engine_kwargs = {"echo": settings.ENV == "development"}
if settings.ENV == "development":
    engine_kwargs["connect_args"] = {"ssl": False}

engine = create_async_engine(settings.DATABASE_URL, **engine_kwargs)

async_session = async_sessionmaker(engine, class_=AsyncSession, expire_on_commit=False)

Base = declarative_base()  # Base class for all models

async def get_db():
    async with async_session() as session:
        yield session
