import { useState } from 'react';
import { useLocation, useNavigate, Navigate } from 'react-router-dom';
import { api, setToken, getToken, getTokenRole } from '../api';

export default function Login() {
  const navigate = useNavigate();
  const location = useLocation();
  const requestedReturnTo =
    typeof location.state?.returnTo === 'string' &&
    location.state.returnTo.startsWith('/loja/')
      ? location.state.returnTo
      : null;
  const [identifier, setIdentifier] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  if (getToken()) {
    const role = getTokenRole();
    const destination = role === 'CLIENT' && requestedReturnTo
      ? requestedReturnTo
      : role === 'ADMIN'
        ? '/dashboard'
        : role === 'STORE_ADMIN'
          ? '/store/manage'
          : role === 'PROVIDER'
            ? '/provider/home'
            : '/client/home';
    return <Navigate to={destination} replace />;
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const resp = await api.post<{ token: string; user: { role: string; name: string } }>(
        '/auth/login',
        { identifier, password },
      );
      setToken(resp.token);
      console.log(`[Auth] Login OK: ${resp.user.name} (${resp.user.role})`);
      if (resp.user.role === 'CLIENT' && requestedReturnTo) {
        navigate(requestedReturnTo, { replace: true, state: location.state });
      } else if (resp.user.role === 'ADMIN') {
        navigate('/dashboard', { replace: true });
      } else if (resp.user.role === 'STORE_ADMIN') {
        navigate('/store/manage', { replace: true });
      } else if (resp.user.role === 'PROVIDER') {
        navigate('/provider/home', { replace: true });
      } else {
        navigate('/client/home', { replace: true });
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Erro desconhecido');
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="login-page">
      <div className="login-card">
        <div className="login-brand"><div className="brand-mark">V</div><span>Velo<strong>Direto</strong></span></div>
        <div className="eyebrow">ACESSO OPERACIONAL</div>
        <h1>Entrar na sua conta</h1>
        <p>Cliente, motorista ou central de operações.</p>
        {error && <div className="error-msg">{error}</div>}
        <form onSubmit={handleSubmit}>
          <input
            placeholder="E-mail ou telefone"
            value={identifier}
            onChange={(e) => setIdentifier(e.target.value)}
            autoComplete="username"
          />
          <input
            type="password"
            placeholder="Senha"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            autoComplete="current-password"
          />
          <button className="btn" disabled={loading}>
            {loading ? 'Entrando…' : 'Entrar'}
          </button>
        </form>
      </div>
    </div>
  );
}
