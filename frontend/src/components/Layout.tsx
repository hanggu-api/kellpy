import { NavLink, useNavigate } from 'react-router-dom';
import type { ReactNode } from 'react';
import { getTokenRole, logout } from '../api';

type NavItem = { to: string; label: string; icon: string };
type NavSection = { label: string; items: NavItem[] };

const ADMIN_SECTIONS: NavSection[] = [
  {
    label: 'Operação',
    items: [
      { to: '/dashboard', label: 'Visão geral', icon: '⌂' },
      { to: '/services', label: 'Viagens', icon: '↗' },
      { to: '/delivery-tracking', label: 'Entregas ao vivo', icon: '⌖' },
      { to: '/users', label: 'Passageiros e usuários', icon: '◉' },
      { to: '/providers', label: 'Motoristas', icon: '◌' },
      { to: '/approvals', label: 'Aprovações', icon: '✓' },
    ],
  },
  {
    label: 'Comerciantes',
    items: [
      { to: '/stores', label: 'Lojas', icon: '▦' },
      { to: '/store-requests', label: 'Solicitações de loja', icon: '＋' },
    ],
  },
  {
    label: 'Plataforma',
    items: [
      { to: '/audit', label: 'Auditoria', icon: '⎗' },
      { to: '/regional-settings', label: 'Preços regionais', icon: '⌖' },
      { to: '/app-assets', label: 'Recursos do app', icon: '▧' },
      { to: '/app-appearance', label: 'Visual do passageiro', icon: '◐' },
      { to: '/provider-appearance', label: 'Visual do motorista', icon: '◑' },
      { to: '/notifications', label: 'Notificações', icon: '◇' },
      { to: '/layout', label: 'Layout do app', icon: '▤' },
      { to: '/security', label: 'Segurança', icon: '⌑' },
    ],
  },
];

const STORE_ADMIN_SECTIONS: NavSection[] = [
  {
    label: 'Sua loja',
    items: [{ to: '/store/manage', label: 'Operação da loja', icon: '▦' }],
  },
];

const PROVIDER_SECTIONS: NavSection[] = [
  {
    label: 'Prestador',
    items: [{ to: '/provider/home', label: 'Início', icon: '⌂' }],
  },
];

interface Props {
  children: ReactNode;
  adminName?: string;
}

export default function Layout({ children, adminName }: Props) {
  const navigate = useNavigate();
  const role = getTokenRole();
  const sections = role === 'ADMIN'
    ? ADMIN_SECTIONS
    : role === 'STORE_ADMIN'
      ? STORE_ADMIN_SECTIONS
      : role === 'PROVIDER'
        ? PROVIDER_SECTIONS
        : [];
  const roleLabel = role === 'ADMIN'
    ? 'Administrador da plataforma'
    : role === 'STORE_ADMIN'
      ? 'Gerente da loja vinculada'
      : 'Prestador de serviços';
  const accountLabel = adminName ?? (
    role === 'ADMIN' ? 'Administrador' : role === 'STORE_ADMIN' ? 'Gerente' : 'Prestador'
  );

  async function handleLogout() {
    await logout();
    navigate('/login', { replace: true });
  }

  return (
    <div className="layout">
      <aside className="sidebar">
        <div className="brand-lockup">
          <div className="brand-mark">V</div>
          <div className="logo">Velo<span>Direto</span></div>
        </div>
        <div className="workspace-label">Central de operações</div>
        <nav aria-label="Navegação principal">
          {sections.map((section) => (
            <div className="nav-section" key={section.label}>
              <h2 className="nav-section-label">{section.label}</h2>
              {section.items.map((item) => (
                <NavLink
                  key={item.to}
                  to={item.to}
                  className={({ isActive }) => (isActive ? 'active' : '')}
                >
                  <span className="nav-icon" aria-hidden="true">{item.icon}</span>
                  <span>{item.label}</span>
                </NavLink>
              ))}
            </div>
          ))}
        </nav>
        <div className="user-info">
          <b>{accountLabel}</b>
          {roleLabel}
        </div>
        <button className="logout" onClick={handleLogout}>Sair</button>
      </aside>
      <main className="content">{children}</main>
    </div>
  );
}
