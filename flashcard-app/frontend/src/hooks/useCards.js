import { useState, useEffect } from 'react';
import { getCards, getCategories } from '../api.js';

export default function useCards() {
  const [cards, setCards] = useState([]);
  const [categories, setCategories] = useState([]);
  const [selectedCategory, setSelectedCategory] = useState(null);
  const [isLoading, setIsLoading] = useState(true);

  useEffect(() => {
    getCategories()
      .then(setCategories)
      .catch(() => setCategories([]));
  }, []);

  useEffect(() => {
    setIsLoading(true);
    getCards(selectedCategory)
      .then(setCards)
      .catch(() => setCards([]))
      .finally(() => setIsLoading(false));
  }, [selectedCategory]);

  return { cards, categories, selectedCategory, setSelectedCategory, isLoading };
}
