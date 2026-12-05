import React, { useState } from 'react';
import { NavLink, useNavigate } from 'react-router';
import {
  LayoutDashboard, Users, FileText, BookOpen,
  BarChart3, MessageSquare, CreditCard, Settings,
  LogOut, ChevronLeft, ChevronRight, GraduationCap, X, Wrench, ClipboardList
} from 'lucide-react';
import { useAuth } from '../../context/AuthContext';

const LOGO_BLUE = '#007BFF';

interface NavItem {
  label: string;
  icon: React.ReactNode;
  path: string;
}

const navItems: NavItem[] = [
  { label: 'Dashboard', icon: <LayoutDashboard size={20} />, path: '/dashboard' },
  { label: 'Users', icon: <Users size={20} />, path: '/users' },
  { label: 'Mock Tests', icon: <FileText size={20} />, path: '/mocks' },
  // This is a comment: Test Builder reachable from sidebar (was Mocks-only)
  { label: 'Test Builder', icon: <Wrench size={20} />, path: '/test-builder' },
  { label: 'Preparation', icon: <BookOpen size={20} />, path: '/preparation' },
  { label: 'Analytics', icon: <BarChart3 size={20} />, path: '/analytics' },
  { label: 'Attempts', icon: <ClipboardList size={20} />, path: '/attempts' },
  { label: 'Community', icon: <MessageSquare size={20} />, path: '/community' },
  { label: 'Subscriptions', icon: <CreditCard size={20} />, path: '/subscriptions' },
  { label: 'Settings', icon: <Settings size={20} />, path: '/settings' },
];

interface SidebarProps {
  mobileOpen: boolean;
  onMobileClose: () => void;
}

export function Sidebar({ mobileOpen, onMobileClose }: SidebarProps) {
  const [collapsed, setCollapsed] = useState(false);
  const { logout } = useAuth();
  const navigate = useNavigate();

  const handleLogout = () => {
    logout();
    navigate('/login');
  };

  const SidebarContent = () => (
    <div className="flex flex-col h-full" style={{ background: '#1A1A2E' }}>
      <div className="flex items-center justify-between px-4 py-5 border-b border-white/10">
        {!collapsed && (
          <div className="flex items-center gap-2">
            <div className="w-8 h-8 rounded-lg flex items-center justify-center" style={{ background: LOGO_BLUE }}>
              <GraduationCap size={18} color="white" />
            </div>
            <span className="text-white font-semibold text-sm leading-tight">Testiva<br /><span style={{ color: LOGO_BLUE }} className="text-xs">Admin</span></span>
          </div>
        )}
        {collapsed && (
          <div className="w-8 h-8 rounded-lg flex items-center justify-center mx-auto" style={{ background: LOGO_BLUE }}>
            <GraduationCap size={18} color="white" />
          </div>
        )}
        <button
          type="button"
          onClick={() => setCollapsed(!collapsed)}
          className="hidden lg:flex text-gray-400 hover:text-white transition-colors duration-200 p-1 rounded cursor-pointer hover:bg-white/10"
        >
          {collapsed ? <ChevronRight size={16} /> : <ChevronLeft size={16} />}
        </button>
        <button
          type="button"
          onClick={onMobileClose}
          className="lg:hidden text-gray-400 hover:text-white cursor-pointer p-1 rounded hover:bg-white/10 transition-colors duration-200"
        >
          <X size={18} />
        </button>
      </div>

      <nav className="flex-1 px-3 py-4 overflow-y-auto space-y-1">
        {navItems.map(item => (
          <NavLink
            key={item.path + item.label}
            to={item.path}
            onClick={onMobileClose}
            className={({ isActive }) =>
              `flex items-center gap-3 px-3 py-2.5 rounded-lg transition-all duration-200 cursor-pointer group
              ${isActive
                ? 'text-white'
                : 'text-gray-400 hover:text-white hover:bg-white/5'
              }`
            }
            style={({ isActive }) => isActive ? { background: `${LOGO_BLUE}22`, color: LOGO_BLUE } : {}}
          >
            {({ isActive }) => (
              <>
                <span style={isActive ? { color: LOGO_BLUE } : {}} className="flex-shrink-0">{item.icon}</span>
                {!collapsed && <span className="text-sm font-medium">{item.label}</span>}
                {!collapsed && isActive && <div className="ml-auto w-1.5 h-1.5 rounded-full" style={{ background: LOGO_BLUE }} />}
              </>
            )}
          </NavLink>
        ))}
      </nav>

      <div className="px-3 pb-4 border-t border-white/10 pt-3">
        <button
          type="button"
          onClick={handleLogout}
          className="flex items-center gap-3 px-3 py-2.5 rounded-lg text-gray-400 hover:text-red-400 hover:bg-red-500/10 transition-all duration-200 w-full cursor-pointer active:scale-[0.98]"
        >
          <LogOut size={20} className="flex-shrink-0" />
          {!collapsed && <span className="text-sm font-medium">Logout</span>}
        </button>
      </div>
    </div>
  );

  return (
    <>
      <div
        className={`hidden lg:flex flex-col flex-shrink-0 transition-all duration-300 ${collapsed ? 'w-16' : 'w-56'}`}
        style={{ height: '100vh', position: 'sticky', top: 0 }}
      >
        <SidebarContent />
      </div>

      {mobileOpen && (
        <div className="lg:hidden fixed inset-0 z-50 flex">
          <div className="fixed inset-0 bg-black/50" onClick={onMobileClose} />
          <div className="relative w-64 flex flex-col">
            <SidebarContent />
          </div>
        </div>
      )}
    </>
  );
}
