import { NavLink, useNavigate } from 'react-router-dom';
import type { ReactNode } from 'react';
import { getTokenRole, logout } from '../api';

const NAV_ITEMS = [
  { to: '/dashboard', label: 'Visão geral', icon: '⌂' },
  { to: '/services', label: 'Viagens', icon: '↗' },
  { to: '/pix-settlements', label: 'Repasses Pix', icon: '⇄', adminOnly: true },
  { to: '/payment-settings', label: 'Pagamentos', icon: '▣', adminOnly: true },
  { to: '/users', label: 'Usuários', icon: '◉' },
  { to: '/providers', label: 'Prestadores', icon: '◌' },
  { to: '/approvals', label: 'Aprovações', icon: '✓' },
  { to: '/audit', label: 'Auditoria', icon: '⎗' },
  { to: '/layout', label: 'Layout do App', icon: '▤' },
];

interface Props {
  children: ReactNode;
  adminName?: string;
}

export default function Layout({ children, adminName }: Props) {
  const navigate = useNavigate();
  const isAdmin = getTokenRole() === 'ADMIN';

  async function handleLogout() {
    console.log('[Auth] Logout do painel admin');
    await logout();
    navigate('/login', { replace: true });
  }

  return (
    <div className="layout">
      <aside className="sidebar">
        <div className="brand-lockup">
          <div className="brand-mark">L</div>
          <div className="logo">Lyft<span>Taxi</span></div>
        </div>
        <div className="workspace-label">Central de operações</div>
        <nav>
          {NAV_ITEMS.filter((item) => !('adminOnly' in item) || isAdmin).map((item) => (
            <NavLink
              key={item.to}
              to={item.to}
              className={({ isActive }) => (isActive ? 'active' : '')}
            >
              <span className="nav-icon" aria-hidden="true">{item.icon}</span>
              <span>{item.label}</span>
            </NavLink>
          ))}
        </nav>
        <div className="user-info">
          <b>{adminName ?? 'Admin'}</b>
          Administrador da plataforma
        </div>
        <button className="logout" onClick={handleLogout}>Sair</button>
      </aside>
      <main className="content">{children}</main>
    </div>
  );
}
