import { useState, useEffect, useRef, useCallback } from 'react';
import useAuth from './hooks/useAuth.js';
import useCards from './hooks/useCards.js';
import { getHealth } from './api.js';
import FlashCard from './components/FlashCard.jsx';
import CategoryFilter from './components/CategoryFilter.jsx';
import ProgressBar from './components/ProgressBar.jsx';
import SimulateUsersPanel from './components/SimulateUsersPanel.jsx';
import './App.css';

function App() {
  const { user, isAdmin, isLoading: authLoading, login, logout } = useAuth();

  if (authLoading) {
    return <div className="loading">Loading...</div>;
  }

  if (!user) {
    return <LoginScreen login={login} />;
  }

  return <MainApp user={user} isAdmin={isAdmin} logout={logout} />;
}

function LoginScreen({ login }) {
  const btnRef = useRef(null);

  useEffect(() => {
    const interval = setInterval(() => {
      if (window.google?.accounts?.id && btnRef.current) {
        clearInterval(interval);
        window.google.accounts.id.initialize({
          client_id: import.meta.env.VITE_GOOGLE_CLIENT_ID,
          callback: (response) => login(response.credential),
        });
        window.google.accounts.id.renderButton(btnRef.current, {
          theme: 'outline',
          size: 'large',
          text: 'signin_with',
        });
      }
    }, 100);
    return () => clearInterval(interval);
  }, [login]);

  return (
    <div className="login-screen">
      <h1>ECE 9016 Cloud Flashcards</h1>
      <p>Sign in with your Google account to start studying.</p>
      <div ref={btnRef} className="google-btn" />
    </div>
  );
}

function MainApp({ user, isAdmin, logout }) {
  const { cards, categories, selectedCategory, setSelectedCategory, isLoading } =
    useCards();
  const [currentIndex, setCurrentIndex] = useState(0);
  const [seen, setSeen] = useState(1);
  const [podHostname, setPodHostname] = useState(null);

  useEffect(() => {
    getHealth()
      .then((data) => setPodHostname(data.hostname))
      .catch(() => setPodHostname(null));
  }, []);

  const resetProgress = useCallback(() => {
    setCurrentIndex(0);
    setSeen(1);
  }, []);

  useEffect(() => {
    resetProgress();
  }, [selectedCategory, resetProgress]);

  function handleNext() {
    const nextIndex = currentIndex + 1;
    if (nextIndex < cards.length) {
      setCurrentIndex(nextIndex);
      setSeen((prev) => Math.max(prev, nextIndex + 1));
    }
  }

  return (
    <div className="app">
      <header className="app-header">
        <h1>Cloud Computing Flashcards</h1>
        <div className="user-info">
          {user.picture && (
            <img src={user.picture} alt="" className="avatar" referrerPolicy="no-referrer" />
          )}
          <span>{user.name}</span>
          <button className="btn btn-logout" onClick={logout}>
            Logout
          </button>
        </div>
      </header>

      <CategoryFilter
        categories={categories}
        selected={selectedCategory}
        onSelect={setSelectedCategory}
      />

      {isLoading ? (
        <div className="loading">Loading cards...</div>
      ) : cards.length === 0 ? (
        <div className="empty">No cards found.</div>
      ) : (
        <>
          <ProgressBar current={seen} total={cards.length} />
          <FlashCard
            key={cards[currentIndex]?.id}
            card={cards[currentIndex]}
            onNext={handleNext}
          />
          {currentIndex >= cards.length - 1 && (
            <p className="done-msg">You've reached the last card!</p>
          )}
        </>
      )}

      {isAdmin && <SimulateUsersPanel />}

      {podHostname && (
        <footer className="pod-indicator">
          Served by: <span className="pod-hostname">{podHostname}</span>
        </footer>
      )}
    </div>
  );
}

export default App;
