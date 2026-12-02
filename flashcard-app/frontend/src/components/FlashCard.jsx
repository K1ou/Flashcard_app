import { useState } from 'react';

const INTERACTIVE_CATEGORIES = ['command'];

export default function FlashCard({ card, onNext }) {
  const [flipped, setFlipped] = useState(false);
  const [userAnswer, setUserAnswer] = useState('');
  const [result, setResult] = useState(null);

  const isInteractive = INTERACTIVE_CATEGORIES.includes(
    card.category?.toLowerCase()
  );

  function handleSubmit(e) {
    e.preventDefault();
    const correct =
      userAnswer.trim().toLowerCase() === card.answer.trim().toLowerCase();
    setResult(correct ? 'correct' : 'incorrect');
    setFlipped(true);
  }

  function handleReveal() {
    setFlipped(true);
  }

  function handleNext() {
    setFlipped(false);
    setUserAnswer('');
    setResult(null);
    onNext();
  }

  return (
    <div className="flashcard">
      <div className="flashcard-category">{card.category}</div>

      {!flipped ? (
        <div className="flashcard-face flashcard-question">
          <p>{card.question}</p>

          {isInteractive ? (
            <form onSubmit={handleSubmit} className="answer-form">
              <input
                type="text"
                value={userAnswer}
                onChange={(e) => setUserAnswer(e.target.value)}
                placeholder="Type your answer..."
                autoFocus
              />
              <button type="submit" className="btn">
                Submit
              </button>
            </form>
          ) : (
            <button className="btn" onClick={handleReveal}>
              Show Answer
            </button>
          )}
        </div>
      ) : (
        <div className="flashcard-face flashcard-answer">
          <p className="answer-text">
            <strong>Answer:</strong> {card.answer}
          </p>

          {isInteractive && result !== null && (
            <div className={`result result-${result}`}>
              {result === 'correct' ? 'Correct!' : 'Incorrect'}
            </div>
          )}

          <button className="btn btn-next" onClick={handleNext}>
            Next Card
          </button>
        </div>
      )}
    </div>
  );
}
