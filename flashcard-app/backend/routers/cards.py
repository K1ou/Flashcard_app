from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import select, text
from sqlalchemy.ext.asyncio import AsyncSession

from auth_utils import verify_session_cookie
from database import get_db
from models import QCard

router = APIRouter()


@router.get("/api/categories")
async def get_categories(
    user: dict = Depends(verify_session_cookie),
    db: AsyncSession = Depends(get_db),
):
    result = await db.execute(
        select(QCard.category).distinct().order_by(QCard.category)
    )
    return result.scalars().all()


@router.get("/api/cards")
async def get_cards(
    category: Optional[str] = Query(None, description="Filter by category"),
    user: dict = Depends(verify_session_cookie),
    db: AsyncSession = Depends(get_db),
):
    """
    Get all flashcards, optionally filtered by category.
    
    Args:
        category: Optional category filter
        user: Authenticated user data (from session cookie)
        db: Database session
        
    Returns:
        List of flashcards with id, question, answer, and category
    """
    query = select(QCard)
    if category:
        query = query.where(QCard.category == category)
    result = await db.execute(query)
    rows = result.scalars().all()
    return [
        {
            "id": row.id,
            "question": row.question,
            "answer": row.answer,
            "category": row.category,
        }
        for row in rows
    ]


@router.get("/api/cards/{card_id}")
async def get_card(
    card_id: int,
    user: dict = Depends(verify_session_cookie),
    db: AsyncSession = Depends(get_db),
):
    """
    Get a single specific flashcard by ID.
    
    Args:
        card_id: The ID of the flashcard to retrieve
        user: Authenticated user data (from session cookie)
        db: Database session
        
    Returns:
        Flashcard with id, question, answer, and category
        
    Raises:
        HTTPException: If card not found (404)
    """
    query = select(QCard).where(QCard.id == card_id)
    result = await db.execute(query)
    card = result.scalar_one_or_none()
    if card is None:
        raise HTTPException(status_code=404, detail="Card not found")
    return {
        "id": card.id,
        "question": card.question,
        "answer": card.answer,
        "category": card.category,
    }
