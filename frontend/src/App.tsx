import { Routes, Route, Navigate } from 'react-router-dom';
import { getToken, getTokenRole } from './api';
import Layout from './components/Layout';
import Login from './pages/Login';
import Dashboard from './pages/Dashboard';
import Users from './pages/Users';
import Providers from './pages/Providers';
import Services from './pages/Services';
import Audit from './pages/Audit';
import Approvals from './pages/Approvals';
import ClientHome from './pages/ClientHome';
import ClientRide from './pages/ClientRide';
import PublicPlace from './pages/PublicPlace';
import ClientPaymentMethod from './pages/ClientPaymentMethod';
import ProviderHome from './pages/ProviderHome';
import LayoutEditor from './pages/LayoutEditor';
import Security from './pages/Security';
import PublicStorefront from './pages/PublicStorefront';

/**
 * Hosts liberados a acessar o painel. O domínio antigo (admin.101service.com.br)
 * é de outro projeto e não pode mais ser aceito aqui por engano.
 */
const ADMIN_HOSTS = ['velodireto.101service.com.br', 'velodireto-admin.pages.dev'];
const LOCAL_HOSTS = ['localhost', '127.0.0.1'];

function isAdminHost(hostname: string): boolean {
  return LOCAL_HOSTS.includes(hostname) || ADMIN_HOSTS.includes(hostname);
}

function RequireAuth({ children, role }: { children: JSX.Element; role?: string | string[] }) {
  const token = getToken();
  if (!token) {
    console.log('[Auth] Acesso sem token - redirecionando para login');
    return <Navigate to="/login" replace />;
  }
  if (role) {
    const tokenRole = getTokenRole();
    if (!Array.isArray(role) && tokenRole !== role || Array.isArray(role) && !role.includes(tokenRole ?? '')) {
      const destination = tokenRole === 'ADMIN'
        ? '/dashboard'
        : tokenRole === 'PROVIDER'
          ? '/provider/home'
          : '/client/home';
      return <Navigate to={destination} replace />;
    }
  }
  if ((role === 'ADMIN' || Array.isArray(role) && role.includes('ADMIN')) && !isAdminHost(window.location.hostname)) {
    return <HostBlocked />;
  }
  return role === 'CLIENT' ? children : <Layout>{children}</Layout>;
}

function HostBlocked() {
  return (
    <main style={{ padding: 40, fontFamily: 'system-ui', textAlign: 'center' }}>
      <h1>Acesso indisponível</h1>
      <p>O painel administrativo está disponível somente em {ADMIN_HOSTS[0]}.</p>
    </main>
  );
}

export default function App() {
  const path = window.location.pathname;
  const isAdminPath = path === '/admin' || path.startsWith('/admin/');
  if (isAdminPath) {
    if (isAdminHost(window.location.hostname)) {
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
      <Route path="/users" element={<RequireAuth role={['ADMIN', 'STORE_ADMIN']}><Users /></RequireAuth>} />
      <Route path="/providers" element={<RequireAuth role="ADMIN"><Providers /></RequireAuth>} />
      <Route path="/services" element={<RequireAuth role="ADMIN"><Services /></RequireAuth>} />
      <Route path="/audit" element={<RequireAuth role="ADMIN"><Audit /></RequireAuth>} />
      <Route path="/approvals" element={<RequireAuth role="ADMIN"><Approvals /></RequireAuth>} />
      <Route path="/layout" element={<RequireAuth role="ADMIN"><LayoutEditor /></RequireAuth>} />
      <Route path="/security" element={<RequireAuth role="ADMIN"><Security /></RequireAuth>} />

      {/* Passageiro (Cliente) */}
      <Route path="/client/home" element={<RequireAuth role="CLIENT"><ClientHome /></RequireAuth>} />
      <Route path="/client/ride/:id" element={<RequireAuth role="CLIENT"><ClientRide /></RequireAuth>} />
      <Route path="/client/ride/:id/payment" element={<RequireAuth role="CLIENT"><ClientPaymentMethod /></RequireAuth>} />

      {/* Motorista (Prestador) */}
      <Route path="/provider/home" element={<RequireAuth role="PROVIDER"><ProviderHome /></RequireAuth>} />

      {/* Página pública de estabelecimento (ex.: /drogariamixipopular) */}
      <Route path="/loja/:slug" element={<PublicStorefront />} />
      <Route path="/:slug" element={<PublicPlace />} />

      {/* Redirecionamentos */}
      <Route path="/" element={<Navigate to="/login" replace />} />
      <Route path="*" element={<Navigate to="/login" replace />} />
    </Routes>
  );
}
