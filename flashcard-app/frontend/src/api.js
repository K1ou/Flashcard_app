const opts = { credentials: 'include' };

async function request(url, options = {}) {
  const res = await fetch(url, { ...opts, ...options });
  if (!res.ok) {
    throw new Error(`${res.status}`);
  }
  return res.json();
}

export function getMe() {
  return request('/api/me');
}

export function getCategories() {
  return request('/api/categories');
}

export function getCards(category) {
  const url = category ? `/api/cards?category=${encodeURIComponent(category)}` : '/api/cards';
  return request(url);
}

export function getCard(id) {
  return request(`/api/cards/${id}`);
}

export function getHealth() {
  return request('/api/health');
}

export function loginWithGoogle(credential) {
  return request('/auth/google', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ credential }),
  });
}

export function logout() {
  return request('/auth/logout', { method: 'POST' });
}
