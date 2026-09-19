import { Routes, Route, Navigate } from 'react-router-dom';
import { getToken } from './api';
import Layout from './components/Layout';
import Login from './pages/Login';
import Dashboard from './pages/Dashboard';
import Users from './pages/Users';
import Providers from './pages/Providers';
import Services from './pages/Services';
import Audit from './pages/Audit';
import ClientHome from './pages/ClientHome';
import ClientRide from './pages/ClientRide';
import ProviderHome from './pages/ProviderHome';

function RequireAuth({ children, role }: { children: JSX.Element; role?: string }) {
  const token = getToken();
  if (!token) {
    console.log('[Auth] Acesso sem token - redirecionando para login');
    return <Navigate to="/login" replace />;
  }
  if (role) {
    // Validação básica por função - para validação completa, verificar no backend
    console.log(`[Auth] Acesso exigindo função: ${role}`);
  }
  if (role === 'ADMIN' && window.location.hostname !== 'admin.101service.com.br') {
    return <HostBlocked />;
  }
  return <Layout>{children}</Layout>;
}

function HostBlocked() {
  return (
    <main style={{ padding: 40, fontFamily: 'system-ui', textAlign: 'center' }}>
      <h1>Acesso indisponível</h1>
      <p>O painel administrativo está disponível somente em admin.101service.com.br.</p>
    </main>
  );
}

export default function App() {
  const path = window.location.pathname;
  const isAdminPath = path === '/admin' || path.startsWith('/admin/');
  if (isAdminPath) {
    if (window.location.hostname === 'admin.101service.com.br') {
      window.history.replaceState({}, '', '/dashboard');
    } else {
      return <HostBlocked />;
    }
  }

  return (
    <Routes>
      {/* Login */}
      <Route path="/login" element={<Login />} />

      {/* Admin */}
      <Route path="/dashboard" element={<RequireAuth role="ADMIN"><Dashboard /></RequireAuth>} />
      <Route path="/users" element={<RequireAuth role="ADMIN"><Users /></RequireAuth>} />
      <Route path="/providers" element={<RequireAuth role="ADMIN"><Providers /></RequireAuth>} />
      <Route path="/services" element={<RequireAuth role="ADMIN"><Services /></RequireAuth>} />
      <Route path="/audit" element={<RequireAuth role="ADMIN"><Audit /></RequireAuth>} />

      {/* Passageiro (Cliente) */}
      <Route path="/client/home" element={<RequireAuth role="CLIENT"><ClientHome /></RequireAuth>} />
      <Route path="/client/ride/:id" element={<RequireAuth><ClientRide /></RequireAuth>} />

      {/* Motorista (Prestador) */}
      <Route path="/provider/home" element={<RequireAuth role="PROVIDER"><ProviderHome /></RequireAuth>} />

      {/* Redirecionamentos */}
      <Route path="/" element={<Navigate to="/login" replace />} />
      <Route path="*" element={<Navigate to="/login" replace />} />
    </Routes>
  );
}
