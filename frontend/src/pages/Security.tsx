import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, ApiError, setToken } from '../api';

export default function Security() {
  const navigate = useNavigate();
  const [currentPassword, setCurrentPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [complete, setComplete] = useState(false);
  const [sessionExpired, setSessionExpired] = useState(false);

  async function handleSubmit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);

    if (newPassword.length < 8 || newPassword.length > 100) {
      setError('A nova senha deve ter entre 8 e 100 caracteres.');
      return;
    }
    if (newPassword !== confirmPassword) {
      setError('A confirmação não corresponde à nova senha.');
      return;
    }

    setLoading(true);
    try {
      await api.post<void>(
        '/auth/change-password',
        { currentPassword, newPassword },
        undefined,
        { clearTokenOnUnauthorized: false },
      );
      setToken(null);
      setCurrentPassword('');
      setNewPassword('');
      setConfirmPassword('');
      setComplete(true);
    } catch (requestError) {
      if (
        requestError instanceof ApiError &&
        (requestError.status === 409 ||
          requestError.status === 401 && requestError.message !== 'Senha atual incorreta')
      ) {
        setToken(null);
        setSessionExpired(true);
      } else if (requestError instanceof ApiError && requestError.status === 401) {
        setError(requestError.message);
      } else {
        setError(requestError instanceof Error ? requestError.message : 'Não foi possível alterar a senha.');
      }
    } finally {
      setLoading(false);
    }
  }

  return (
    <section className="security-page">
      <header className="page-header">
        <div>
          <h1 className="page-title">Segurança</h1>
          <p className="section-subtitle">Altere a senha de acesso ao painel administrativo.</p>
        </div>
      </header>

      <div className="security-panel">
        {complete ? (
          <div className="security-result">
            <div className="success-msg" role="status">
              Senha alterada. Por segurança, encerrei sua sessão. Entre novamente com a nova senha.
            </div>
            <button className="btn btn-primary" type="button" onClick={() => navigate('/login', { replace: true })}>
              Ir para o login
            </button>
          </div>
        ) : sessionExpired ? (
          <div className="security-result">
            <div className="error-msg" role="alert">Sua sessão expirou. Entre novamente para alterar a senha.</div>
            <button className="btn btn-primary" type="button" onClick={() => navigate('/login', { replace: true })}>
              Ir para o login
            </button>
          </div>
        ) : (
          <>
            <h2>Trocar senha</h2>
            <p className="security-description">
              Informe sua senha atual e escolha uma nova senha com 8 a 100 caracteres.
            </p>
            {error && <div className="error-msg" role="alert">{error}</div>}
            <form className="security-form" onSubmit={handleSubmit}>
              <label className="form-group">
                <span>Senha atual</span>
                <input
                  className="form-input"
                  type="password"
                  autoComplete="current-password"
                  value={currentPassword}
                  onChange={(event) => setCurrentPassword(event.target.value)}
                  required
                />
              </label>
              <label className="form-group">
                <span>Nova senha</span>
                <input
                  className="form-input"
                  type="password"
                  autoComplete="new-password"
                  minLength={8}
                  maxLength={100}
                  value={newPassword}
                  onChange={(event) => setNewPassword(event.target.value)}
                  required
                />
              </label>
              <label className="form-group">
                <span>Confirmar nova senha</span>
                <input
                  className="form-input"
                  type="password"
                  autoComplete="new-password"
                  minLength={8}
                  maxLength={100}
                  value={confirmPassword}
                  onChange={(event) => setConfirmPassword(event.target.value)}
                  required
                />
              </label>
              <button className="btn btn-primary" type="submit" disabled={loading}>
                {loading ? 'Salvando…' : 'Alterar senha'}
              </button>
            </form>
          </>
        )}
      </div>
    </section>
  );
}
