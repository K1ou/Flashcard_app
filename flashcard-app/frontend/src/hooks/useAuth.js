import { useState, useEffect, useCallback } from 'react';
import { getMe, loginWithGoogle, logout as apiLogout } from '../api.js';

export default function useAuth() {
  const [user, setUser] = useState(null);
  const [isLoading, setIsLoading] = useState(true);

  useEffect(() => {
    getMe()
      .then(setUser)
      .catch(() => setUser(null))
      .finally(() => setIsLoading(false));
  }, []);

  const login = useCallback(async (credential) => {
    await loginWithGoogle(credential);
    const me = await getMe();
    setUser(me);
  }, []);

  const logout = useCallback(async () => {
    await apiLogout();
    setUser(null);
  }, []);

  return {
    user,
    isAdmin: !!user?.is_admin,
    isLoading,
    login,
    logout,
  };
}
