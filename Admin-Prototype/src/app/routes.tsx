import { createBrowserRouter, Navigate, Link } from 'react-router';
import React from 'react';
import { FileQuestion } from 'lucide-react';
import { DashboardLayout } from './components/layout/DashboardLayout';
import { Login } from './pages/Login';
import { Dashboard } from './pages/Dashboard';
import { Users } from './pages/Users';
import { Mocks } from './pages/Mocks';
import { Preparation } from './pages/Preparation';
import { Analytics } from './pages/Analytics';
import { Community } from './pages/Community';
import { Subscriptions } from './pages/Subscriptions';
import { Settings } from './pages/Settings';
import { TestBuilder } from './pages/TestBuilder';
import { AttemptInspector } from './pages/AttemptInspector';
import { Button } from './components/ui/button';

function NotFoundPage() {
  return (
    <div className="min-h-screen flex items-center justify-center px-4" style={{ background: '#F5F7FA' }}>
      <div className="text-center max-w-md">
        <div
          className="w-20 h-20 rounded-2xl flex items-center justify-center mx-auto mb-5"
          style={{ background: '#007BFF10' }}
        >
          <FileQuestion size={36} style={{ color: '#007BFF' }} />
        </div>
        <p className="text-sm font-semibold tracking-wide mb-2" style={{ color: '#007BFF' }}>
          404
        </p>
        <h1 className="text-2xl font-bold mb-2" style={{ color: '#1A1A1A' }}>
          Page not found
        </h1>
        <p className="text-gray-500 text-sm mb-8">
          The page you&apos;re looking for doesn&apos;t exist or may have moved.
        </p>
        <Button asChild size="lg">
          <Link to="/dashboard">Go to Dashboard</Link>
        </Button>
      </div>
    </div>
  );
}

export const router = createBrowserRouter([
  {
    path: '/login',
    Component: Login,
  },
  {
    path: '/',
    Component: DashboardLayout,
    children: [
      { index: true, Component: () => <Navigate to="/dashboard" replace /> },
      { path: 'dashboard', Component: Dashboard },
      { path: 'users', Component: Users },
      { path: 'mocks', Component: Mocks },
      { path: 'preparation', Component: Preparation },
      { path: 'analytics', Component: Analytics },
      { path: 'attempts', Component: AttemptInspector },
      { path: 'community', Component: Community },
      { path: 'subscriptions', Component: Subscriptions },
      { path: 'test-builder', Component: TestBuilder },
      { path: 'settings', Component: Settings },
    ],
  },
  {
    path: '*',
    Component: NotFoundPage,
  },
]);