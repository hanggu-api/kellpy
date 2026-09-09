import { Routes, Route, Navigate } from 'react-router-dom';
import { getToken } from './api';
import Layout from './components/Layout';
import Login from './pages/Login';
import Dashboard from './pages/Dashboard';
import Users from './pages/Users';
import Providers from './pages/Providers';
import Services from './pages/Services';
import Audit from './pages/Audit';

function RequireAdmin({ children }: { children: JSX.Element }) {
  const authed = Boolean(getToken());
  if (!authed) {
    console.log('[Auth] Acesso sem token - redirecionando para login');
    return <Navigate to="/login" replace />;
  }
  return <Layout>{children}</Layout>;
}

export default function App() {
  return (
    <Routes>
      <Route path="/login" element={<Login />} />
      <Route path="/" element={<Navigate to="/dashboard" replace />} />
      <Route path="/dashboard" element={<RequireAdmin><Dashboard /></RequireAdmin>} />
      <Route path="/users" element={<RequireAdmin><Users /></RequireAdmin>} />
      <Route path="/providers" element={<RequireAdmin><Providers /></RequireAdmin>} />
      <Route path="/services" element={<RequireAdmin><Services /></RequireAdmin>} />
      <Route path="/audit" element={<RequireAdmin><Audit /></RequireAdmin>} />
      <Route path="*" element={<Navigate to="/dashboard" replace />} />
    </Routes>
  );
}
