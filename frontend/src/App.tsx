import { lazy, Suspense } from 'react';
import { Navigate, Route, Routes } from 'react-router-dom';
import { getToken, getTokenRole } from './api';
import Layout from './components/Layout';

const AppAppearanceEditor = lazy(() => import('./pages/AppAppearanceEditor'));
const AppAssets = lazy(() => import('./pages/AppAssets'));
const Approvals = lazy(() => import('./pages/Approvals'));
const Audit = lazy(() => import('./pages/Audit'));
const ClientHome = lazy(() => import('./pages/ClientHome'));
const ClientPaymentMethod = lazy(() => import('./pages/ClientPaymentMethod'));
const ClientRide = lazy(() => import('./pages/ClientRide'));
const Dashboard = lazy(() => import('./pages/Dashboard'));
const DeliveryTracking = lazy(() => import('./pages/DeliveryTracking'));
const LayoutEditor = lazy(() => import('./pages/LayoutEditor'));
const Login = lazy(() => import('./pages/Login'));
const Providers = lazy(() => import('./pages/Providers'));
const PublicPlace = lazy(() => import('./pages/PublicPlace'));
const PublicStorefront = lazy(() => import('./pages/PublicStorefront'));
const PushNotificationComposer = lazy(() => import('./pages/PushNotificationComposer'));
const RegionalSettings = lazy(() => import('./pages/RegionalSettings'));
const Security = lazy(() => import('./pages/Security'));
const Services = lazy(() => import('./pages/Services'));
const StoreManagement = lazy(() => import('./pages/StoreManagement'));
const StoreRequests = lazy(() => import('./pages/StoreRequests'));
const Stores = lazy(() => import('./pages/Stores'));
const Users = lazy(() => import('./pages/Users'));
const ProviderHome = lazy(() => import('./pages/ProviderHome'));

const ADMIN_HOSTS = ['velodireto.101service.com.br', 'velodireto-admin.pages.dev'];
const LOCAL_HOSTS = ['localhost', '127.0.0.1'];

function isAdminHost(hostname: string): boolean {
  return LOCAL_HOSTS.includes(hostname) || ADMIN_HOSTS.includes(hostname);
}

function RequireAuth({
  children,
  role,
}: {
  children: JSX.Element;
  role?: string | string[];
}) {
  const token = getToken();
  if (!token) return <Navigate to="/login" replace />;

  const tokenRole = getTokenRole();
  if (
    role &&
    (Array.isArray(role) ? !role.includes(tokenRole ?? '') : tokenRole !== role)
  ) {
    const destination = tokenRole === 'ADMIN'
      ? '/dashboard'
      : tokenRole === 'STORE_ADMIN'
        ? '/store/manage'
        : tokenRole === 'PROVIDER'
          ? '/provider/home'
          : '/client/home';
    return <Navigate to={destination} replace />;
  }

  const managementRoute = role === 'ADMIN' || role === 'STORE_ADMIN';
  if (managementRoute && !isAdminHost(window.location.hostname)) {
    return <HostBlocked />;
  }
  return role === 'CLIENT' ? children : <Layout>{children}</Layout>;
}

function HostBlocked() {
  return (
    <main className="access-blocked">
      <h1>Acesso indisponível</h1>
      <p>O painel está disponível somente em {ADMIN_HOSTS[0]}.</p>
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
    <Suspense fallback={<main className="loading">Carregando página...</main>}>
    <Routes>
      <Route path="/login" element={<Login />} />

      <Route path="/dashboard" element={<RequireAuth role="ADMIN"><Dashboard /></RequireAuth>} />
      <Route path="/users" element={<RequireAuth role="ADMIN"><Users /></RequireAuth>} />
      <Route path="/providers" element={<RequireAuth role="ADMIN"><Providers /></RequireAuth>} />
      <Route path="/services" element={<RequireAuth role="ADMIN"><Services /></RequireAuth>} />
      <Route path="/delivery-tracking" element={<RequireAuth role="ADMIN"><DeliveryTracking /></RequireAuth>} />
      <Route path="/stores" element={<RequireAuth role="ADMIN"><Stores /></RequireAuth>} />
      <Route path="/store-requests" element={<RequireAuth role="ADMIN"><StoreRequests /></RequireAuth>} />
      <Route path="/approvals" element={<RequireAuth role="ADMIN"><Approvals /></RequireAuth>} />
      <Route path="/audit" element={<RequireAuth role="ADMIN"><Audit /></RequireAuth>} />
      <Route path="/regional-settings" element={<RequireAuth role="ADMIN"><RegionalSettings /></RequireAuth>} />
      <Route path="/app-assets" element={<RequireAuth role="ADMIN"><AppAssets /></RequireAuth>} />
      <Route path="/app-appearance" element={<RequireAuth role="ADMIN"><AppAppearanceEditor audience="CLIENT" /></RequireAuth>} />
      <Route path="/provider-appearance" element={<RequireAuth role="ADMIN"><AppAppearanceEditor audience="PROVIDER" /></RequireAuth>} />
      <Route path="/notifications" element={<RequireAuth role="ADMIN"><PushNotificationComposer /></RequireAuth>} />
      <Route path="/layout" element={<RequireAuth role="ADMIN"><LayoutEditor /></RequireAuth>} />
      <Route path="/security" element={<RequireAuth role="ADMIN"><Security /></RequireAuth>} />

      <Route path="/store/manage" element={<RequireAuth role="STORE_ADMIN"><StoreManagement /></RequireAuth>} />
      <Route path="/client/home" element={<RequireAuth role="CLIENT"><ClientHome /></RequireAuth>} />
      <Route path="/client/ride/:id" element={<RequireAuth role="CLIENT"><ClientRide /></RequireAuth>} />
      <Route path="/client/ride/:id/payment" element={<RequireAuth role="CLIENT"><ClientPaymentMethod /></RequireAuth>} />
      <Route path="/provider/home" element={<RequireAuth role="PROVIDER"><ProviderHome /></RequireAuth>} />

      <Route path="/loja/:slug" element={<PublicStorefront />} />
      <Route path="/:slug" element={<PublicPlace />} />
      <Route path="/" element={<Navigate to="/login" replace />} />
      <Route path="*" element={<Navigate to="/login" replace />} />
    </Routes>
    </Suspense>
  );
}
