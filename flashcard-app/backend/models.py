from sqlalchemy import Column, Integer, Text, TIMESTAMP
from database import Base

class QCard(Base):
    __tablename__ = "qcards"

    id = Column(Integer, primary_key=True)
    question = Column(Text, nullable=False)
    answer = Column(Text, nullable=False)
    category = Column(Text, nullable=False)
    created_at = Column(TIMESTAMP, nullable=True)

    def __repr__(self):
        return f"<QCard(id={self.id}, question='{self.question}', answer='{self.answer}', category='{self.category}', created_at='{self.created_at}')>"
