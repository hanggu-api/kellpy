import { NavLink, useNavigate } from 'react-router-dom';
import type { ReactNode } from 'react';
import { setToken } from '../api';

const NAV_ITEMS = [
  { to: '/dashboard', label: 'Visão geral', icon: '⌂' },
  { to: '/users', label: 'Usuários', icon: '◉' },
  { to: '/providers', label: 'Prestadores', icon: '◌' },
  { to: '/services', label: 'Serviços', icon: '↗' },
  { to: '/audit', label: 'Auditoria', icon: '✓' },
];

interface Props {
  children: ReactNode;
  adminName?: string;
}

export default function Layout({ children, adminName }: Props) {
  const navigate = useNavigate();

  function handleLogout() {
    console.log('[Auth] Logout do painel admin');
    setToken(null);
    navigate('/login', { replace: true });
  }

  return (
    <div className="layout">
      <aside className="sidebar">
        <div className="brand-lockup">
          <div className="brand-mark" style={{ background: 'linear-gradient(135deg, #ff00bf, #e600ac)', color: '#fff' }}>L</div>
          <div className="logo">Lyft<span>Taxi</span></div>
        </div>
        <div className="workspace-label">Central de operações</div>
        <nav>
          {NAV_ITEMS.map((item) => (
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
