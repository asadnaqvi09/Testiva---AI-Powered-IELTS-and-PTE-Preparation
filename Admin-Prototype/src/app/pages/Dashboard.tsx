import React, { useState, useEffect } from 'react';
import { useNavigate } from 'react-router';
import { Users, FileText, BookOpen, TrendingUp, ArrowRight, Plus, Activity, Headphones, Mic, PenTool } from 'lucide-react';
import { useAuth } from '../context/AuthContext';
import { getDashboardStats, fetchAllTests, getPrepLessons } from '../services/api';
import { toast } from 'sonner';
import { EmptyState, PageLoader, PageHeader, StatCard } from '../components/shared';
import { Button } from '../components/ui/button';

export function Dashboard() {
  const { user } = useAuth();
  const navigate = useNavigate();

  const [loading, setLoading] = useState(true);
  const [stats, setStats] = useState({
    totalUsers: 0,
    activeSubs: 0,
    totalMocks: 0,
    totalPrepContent: 0,
  });
  const [recentMocks, setRecentMocks] = useState<any[]>([]);
  const [recentPrep, setRecentPrep] = useState<any[]>([]);

  useEffect(() => {
    async function loadDashboardData() {
      try {
        setLoading(true);
        const failures: string[] = [];

        const [statsRes, mocksRes, prepRes] = await Promise.all([
          getDashboardStats().catch(err => {
            console.error('Stats API Error:', err);
            failures.push('stats');
            return null;
          }),
          fetchAllTests(1, 4).catch(err => {
            console.error('Mocks API Error Handled:', err);
            failures.push('mocks');
            return null;
          }),
          getPrepLessons().catch(err => {
            console.error('Prep API Error Handled:', err);
            failures.push('prep');
            return null;
          }),
        ]);

        let computedMocksCount = 0;
        let computedPrepCount = 0;

        if (mocksRes?.success && Array.isArray(mocksRes.data)) {
          setRecentMocks(mocksRes.data.slice(0, 4));
          computedMocksCount = mocksRes.count || mocksRes.data.length || 0;
        }

        if (prepRes?.success && Array.isArray(prepRes.data)) {
          setRecentPrep(prepRes.data.slice(0, 3));
          computedPrepCount = prepRes.count || prepRes.data.length || 0;
        }

        if (statsRes?.success && statsRes.data) {
          const rawData = statsRes.data;
          const basicCount = parseInt(rawData.basic_users || '0', 10);
          const premiumCount = parseInt(rawData.premium_users || '0', 10);

          setStats({
            totalUsers: parseInt(rawData.total_users || '0', 10),
            activeSubs: basicCount + premiumCount,
            totalMocks: computedMocksCount,
            totalPrepContent: computedPrepCount,
          });
        } else {
          failures.push('stats');
          setStats({
            totalUsers: 0,
            activeSubs: 0,
            totalMocks: computedMocksCount,
            totalPrepContent: computedPrepCount,
          });
        }

        if (failures.length > 0) {
          toast.error('Some dashboard data failed to load. Try refreshing the page.');
        }
      } catch (error: any) {
        console.error('Dashboard synchronization crashed:', error);
        toast.error(error?.message || 'Failed to load dashboard.');
      } finally {
        setLoading(false);
      }
    }

    loadDashboardData();
  }, []);

  if (loading) {
    return <PageLoader message="Synchronizing database metrics…" className="h-[70vh]" />;
  }

  return (
    <div className="space-y-6 max-w-7xl mx-auto">
      <PageHeader
        title="Dashboard"
        subtitle={`Welcome back, ${user?.name || 'Administrator'}`}
      />

      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
        <StatCard
          icon={<Users size={22} />}
          label="Total Users"
          value={stats.totalUsers}
          sub="Live registered profiles"
          color="#007BFF"
          onClick={() => navigate('/users')}
        />
        
        <StatCard
          icon={<TrendingUp size={22} />}
          label="Active Subs"
          value={stats.activeSubs}
          sub="Basic & Premium premium tiers"
          color="#28A745"
          onClick={() => navigate('/users')}
        />
        
        <StatCard
          icon={<FileText size={22} />}
          label="Mock Tests"
          value={stats.totalMocks}
          sub="Full-length system exams"
          color="#8B5CF6"
          onClick={() => navigate('/mocks')}
        />
        
        <StatCard
          icon={<BookOpen size={22} />}
          label="Prep Content"
          value={stats.totalPrepContent}
          sub="Active core resource materials"
          color="#F59E0B"
          onClick={() => navigate('/preparation')}
        />
      </div>

      <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
        {[
          { icon: <BookOpen size={18} />, title: 'Reading', body: 'Auto-marked vs answer key. Band from Academic Reading table.', color: '#7C3AED' },
          { icon: <Headphones size={18} />, title: 'Listening', body: 'Upload HTTPS audio in Test Builder. Auto-marked + Listening band table.', color: '#16A34A' },
          { icon: <PenTool size={18} />, title: 'Writing', body: 'Gemini Flash scores 4 criteria. Under-length essays are capped.', color: '#EA580C' },
          { icon: <Mic size={18} />, title: 'Speaking', body: 'Student records in-app. Gemini STT then band vs question + cue.', color: '#DB2777' },
        ].map((mod) => (
          <div key={mod.title} className="bg-white rounded-xl p-4 border shadow-sm" style={{ borderColor: '#E5E7EB' }}>
            <div className="w-9 h-9 rounded-lg flex items-center justify-center mb-3" style={{ background: `${mod.color}18`, color: mod.color }}>
              {mod.icon}
            </div>
            <p className="text-sm font-semibold" style={{ color: '#1A1A1A' }}>{mod.title}</p>
            <p className="text-xs text-gray-500 mt-1 leading-relaxed">{mod.body}</p>
          </div>
        ))}
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        <div className="bg-white rounded-xl border shadow-sm flex flex-col justify-between" style={{ borderColor: '#E5E7EB' }}>
          <div>
            <div className="flex items-center justify-between px-5 py-4 border-b" style={{ borderColor: '#E5E7EB' }}>
              <h3 className="font-semibold text-sm uppercase tracking-wider text-gray-500">Recent Mock Tests</h3>
              <button
                type="button"
                onClick={() => navigate('/mocks')}
                className="text-xs font-semibold flex items-center gap-1 text-blue-600 hover:underline transition-opacity duration-200 hover:opacity-80"
              >
                View Mocks <ArrowRight size={12} />
              </button>
            </div>
            <div className="divide-y" style={{ borderColor: '#F5F7FA' }}>
              {recentMocks.length === 0 ? (
                <EmptyState
                  compact
                  icon={<FileText size={24} />}
                  title="No mock tests yet"
                  description="Build your first exam in Test Builder."
                  action={
                    <Button size="sm" onClick={() => navigate('/test-builder')}>
                      <Plus size={14} /> Open Test Builder
                    </Button>
                  }
                />
              ) : (
                recentMocks.map(mock => (
                  <div key={mock.id || mock._id} className="flex items-center gap-3 px-5 py-3 hover:bg-gray-50/50 transition-colors">
                    <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0" style={{ background: '#007BFF12' }}>
                      <FileText size={16} style={{ color: '#007BFF' }} />
                    </div>
                    <div className="flex-1 min-w-0">
                      <p className="text-sm font-medium truncate" style={{ color: '#1A1A1A' }}>{mock.title}</p>
                      <p className="text-xs text-gray-400">{mock.exam_type || mock.testType || 'General'} · {mock.sections?.length || 4} Sections</p>
                    </div>
                    <span className="text-xs px-2 py-0.5 rounded-full font-medium"
                      style={mock.status === 'published' ? { background: '#28A74515', color: '#28A745' } : { background: '#F59E0B15', color: '#F59E0B' }}>
                      {mock.status || 'Active'}
                    </span>
                  </div>
                ))
              )}
            </div>
          </div>
        </div>

        <div className="bg-white rounded-xl border shadow-sm flex flex-col justify-between" style={{ borderColor: '#E5E7EB' }}>
          <div>
            <div className="flex items-center justify-between px-5 py-4 border-b" style={{ borderColor: '#E5E7EB' }}>
              <h3 className="font-semibold text-sm uppercase tracking-wider text-gray-500">Recent Prep Content</h3>
              <button
                type="button"
                onClick={() => navigate('/preparation')}
                className="text-xs font-semibold flex items-center gap-1 text-blue-600 hover:underline transition-opacity duration-200 hover:opacity-80"
              >
                View Content <ArrowRight size={12} />
              </button>
            </div>
            <div className="divide-y" style={{ borderColor: '#F5F7FA' }}>
              {recentPrep.length === 0 ? (
                <EmptyState
                  compact
                  icon={<BookOpen size={24} />}
                  title="No prep content yet"
                  description="Add lessons so students can start preparing."
                  action={
                    <Button size="sm" variant="secondary" onClick={() => navigate('/preparation')}>
                      <Plus size={14} /> Add Content
                    </Button>
                  }
                />
              ) : (
                recentPrep.map(item => (
                  <div key={item.id || item._id} className="flex items-center gap-3 px-5 py-3 hover:bg-gray-50/50 transition-colors">
                    <div className="w-9 h-9 rounded-lg flex items-center justify-center flex-shrink-0" style={{ background: '#F59E0B12' }}>
                      <BookOpen size={16} style={{ color: '#F59E0B' }} />
                    </div>
                    <div className="flex-1 min-w-0">
                      <p className="text-sm font-medium truncate" style={{ color: '#1A1A1A' }}>{item.title}</p>
                      <p className="text-xs text-gray-400">{item.test_type || 'General'} Portal · Module Section: {item.section || 'All'}</p>
                    </div>
                    <span className="text-xs px-2 py-0.5 rounded-full font-medium bg-green-50 text-green-700">
                      Active
                    </span>
                  </div>
                ))
              )}
            </div>
          </div>
        </div>
      </div>

      <div className="bg-white rounded-xl border shadow-sm p-5" style={{ borderColor: '#E5E7EB' }}>
        <h3 className="text-sm font-semibold uppercase tracking-wider text-gray-500 mb-4">Quick Actions Panel Controls</h3>
        <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
          {[
            { label: 'Create Mock', icon: <Plus size={15} />, path: '/mocks', color: '#007BFF' },
            { label: 'Add Content', icon: <BookOpen size={15} />, path: '/preparation', color: '#8B5CF6' },
            { label: 'View Users', icon: <Users size={15} />, path: '/users', color: '#28A745' },
            { label: 'Analytics', icon: <Activity size={15} />, path: '/analytics', color: '#F59E0B' },
          ].map(action => (
            <button
              key={action.label}
              type="button"
              onClick={() => navigate(action.path)}
              className="flex items-center justify-center gap-2 px-4 py-3 rounded-xl text-sm font-semibold transition-all duration-200 hover:opacity-90 hover:shadow-md shadow-sm active:scale-[0.98]"
              style={{ background: `${action.color}12`, color: action.color, border: `1px solid ${action.color}25` }}
            >
              {action.icon}
              {action.label}
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}