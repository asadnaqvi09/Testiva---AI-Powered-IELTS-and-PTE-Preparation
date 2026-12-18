import React, { useState } from 'react';
import { useNavigate, Navigate } from 'react-router';
import { Eye, EyeOff, GraduationCap, AlertCircle, X, CheckCircle2, Mail, Lock } from 'lucide-react';
import { useAuth } from '../context/AuthContext';
import { forgotPasswordAPI, verifyOtpAPI, resetPasswordAPI, resendOtpAPI } from '../services/api';
import { toast } from 'sonner';

export function Login() {
  const { login, isAuthenticated, loading: authLoading } = useAuth();
  const navigate = useNavigate();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [showPass, setShowPass] = useState(false);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);
  const [showForgot, setShowForgot] = useState(false);
  const [forgotStep, setForgotStep] = useState<'email' | 'otp' | 'password' | 'done'>('email');
  const [forgotEmail, setForgotEmail] = useState('');
  const [forgotOtp, setForgotOtp] = useState('');
  const [forgotPassword, setForgotPassword] = useState('');
  const [forgotLoading, setForgotLoading] = useState(false);
  const [forgotError, setForgotError] = useState('');

  if (authLoading) return null;
  if (isAuthenticated) return <Navigate to="/dashboard" replace />;

  const handleLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    if (!email || !password) { setError('Please fill in all fields.'); return; }
    setLoading(true);
    const result = await login(email, password);
    setLoading(false);
    if (result.success) {
      toast.success('Login successful! Welcome back.');
      navigate('/dashboard');
    } else {
      setError(result.message || 'Invalid credentials. Please try again.');
    }
  };

  const resetForgot = () => {
    setShowForgot(false);
    setForgotStep('email');
    setForgotEmail('');
    setForgotOtp('');
    setForgotPassword('');
    setForgotError('');
  };

  const handleForgotSendOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setForgotError('');
    if (!forgotEmail.trim()) {
      setForgotError('Email is required');
      return;
    }
    setForgotLoading(true);
    try {
      const data: any = await forgotPasswordAPI(forgotEmail.trim().toLowerCase());
      setForgotStep('otp');
      if (data?.devOtp) {
        toast.warning(
          `DEV OTP (email not sent): ${data.devOtp}. Fix EMAIL_PASS (Gmail App Password) or unset ALLOW_DEV_OTP.`,
        );
      } else {
        toast.success('OTP sent to your email');
      }
    } catch (err: any) {
      setForgotError(err?.message || 'Failed to send OTP');
      toast.error(err?.message || 'Failed to send OTP');
    } finally {
      setForgotLoading(false);
    }
  };

  const handleForgotVerifyOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setForgotError('');
    if (!forgotOtp.trim()) {
      setForgotError('OTP is required');
      return;
    }
    setForgotLoading(true);
    try {
      await verifyOtpAPI(forgotEmail.trim().toLowerCase(), forgotOtp.trim(), 'reset');
      setForgotStep('password');
      toast.success('OTP verified');
    } catch (err: any) {
      setForgotError(err?.message || 'Invalid OTP');
      toast.error(err?.message || 'Invalid OTP');
    } finally {
      setForgotLoading(false);
    }
  };

  const handleForgotResetPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setForgotError('');
    if (forgotPassword.length < 8) {
      setForgotError('Password must be at least 8 characters');
      return;
    }
    setForgotLoading(true);
    try {
      await resetPasswordAPI({
        email: forgotEmail.trim().toLowerCase(),
        new_password: forgotPassword,
      });
      setForgotStep('done');
      toast.success('Password reset successful');
    } catch (err: any) {
      setForgotError(err?.message || 'Reset failed');
      toast.error(err?.message || 'Reset failed');
    } finally {
      setForgotLoading(false);
    }
  };

  const handleResendOtp = async () => {
    setForgotLoading(true);
    try {
      const data: any = await resendOtpAPI(forgotEmail.trim().toLowerCase(), 'reset');
      if (data?.devOtp) {
        toast.warning(
          `DEV OTP (email not sent): ${data.devOtp}. Fix EMAIL_PASS (Gmail App Password) or unset ALLOW_DEV_OTP.`,
        );
      } else {
        toast.success('OTP resent');
      }
    } catch (err: any) {
      toast.error(err?.message || 'Resend failed');
    } finally {
      setForgotLoading(false);
    }
  };

  // This is a comment: hardcoded quick-fill disabled outside DEV (security)
  const fillCredential = (type: 'admin') => {
    if (!import.meta.env.DEV) {
      setError('Quick fill is disabled outside development.');
      return;
    }
    if (type === 'admin') {
      setEmail(import.meta.env.VITE_DEV_ADMIN_EMAIL || '');
      setPassword(import.meta.env.VITE_DEV_ADMIN_PASSWORD || '');
    }
    setError('');
  };

  const inputCls =
    'w-full py-2.5 rounded-lg border border-gray-200 bg-gray-50 text-sm text-[#1A1A1A] transition focus:outline-none focus:bg-white focus:border-[#007BFF] focus:ring-2 focus:ring-blue-200';
  const modalBtnCls =
    'w-full py-2.5 rounded-lg text-white text-sm font-medium cursor-pointer bg-[#007BFF] hover:opacity-90 active:scale-[0.98] transition-all duration-200 disabled:opacity-60 disabled:cursor-not-allowed';

  const highlights = [
    'Manage tests, mocks and lessons',
    'Moderate the community with AI',
    'Track users and subscriptions',
  ];

  return (
    <div className="min-h-screen flex bg-[#F5F7FA]">
      <div className="relative overflow-hidden hidden lg:flex flex-col justify-between w-[440px] p-10 text-white bg-gradient-to-br from-[#1A1A2E] to-[#007BFF]">
        <div aria-hidden className="absolute -right-24 -bottom-24 w-72 h-72 rounded-full bg-white/5" />
        <div aria-hidden className="absolute -right-8 top-1/3 w-40 h-40 rounded-full bg-white/5" />
        <div className="relative flex items-center gap-3">
          <div className="w-10 h-10 rounded-xl bg-white/20 flex items-center justify-center">
            <GraduationCap size={22} className="text-white" />
          </div>
          <div>
            <p className="font-bold text-lg leading-tight">Testiva Admin</p>
            <p className="text-xs text-blue-200">AI-Powered IELTS & PTE Preparation</p>
          </div>
        </div>
        <div className="relative">
          <h2 className="text-4xl font-bold mb-4 leading-tight">Manage. Teach.<br />Empower.</h2>
          <p className="text-blue-100 text-sm leading-relaxed max-w-xs">One place to run your IELTS & PTE platform: content, users, community and subscriptions.</p>
        </div>
        <ul className="relative space-y-3">
          {highlights.map((text) => (
            <li key={text} className="flex items-center gap-3 bg-white/10 backdrop-blur-sm rounded-lg p-3">
              <CheckCircle2 size={16} className="text-green-300 flex-shrink-0" />
              <span className="text-sm text-blue-50">{text}</span>
            </li>
          ))}
        </ul>
      </div>

      <div className="flex-1 flex items-center justify-center px-6 py-12">
        <div className="w-full max-w-md">
          <div className="lg:hidden flex items-center gap-2 mb-8">
            <div className="w-9 h-9 rounded-xl flex items-center justify-center bg-[#007BFF]">
              <GraduationCap size={18} className="text-white" />
            </div>
            <span className="font-bold text-lg text-[#1A1A1A]">Testiva Admin</span>
          </div>

          <div className="bg-white rounded-2xl shadow-lg p-8 border border-gray-200">
            <h1 className="font-bold mb-1 text-2xl text-[#1A1A1A]">Welcome back</h1>
            <p className="text-sm text-gray-500 mb-6">Sign in to your admin account</p>

            {error && (
              <div role="alert" className="flex items-center gap-2 px-4 py-3 rounded-lg mb-4 text-sm bg-red-50 text-[#DC3545] border border-red-200">
                <AlertCircle size={16} className="flex-shrink-0" />
                {error}
              </div>
            )}

            <form onSubmit={handleLogin} className="space-y-4">
              <div>
                <label htmlFor="login-email" className="block text-sm font-medium mb-1.5 text-[#1A1A1A]">Email</label>
                <div className="relative">
                  <Mail size={16} className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400 pointer-events-none" />
                  <input
                    id="login-email"
                    type="email"
                    autoComplete="username"
                    autoFocus
                    value={email}
                    onChange={e => setEmail(e.target.value)}
                    placeholder="admin@example.com"
                    className={`${inputCls} pl-10 pr-4`}
                  />
                </div>
              </div>
              <div>
                <label htmlFor="login-password" className="block text-sm font-medium mb-1.5 text-[#1A1A1A]">Password</label>
                <div className="relative">
                  <Lock size={16} className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400 pointer-events-none" />
                  <input
                    id="login-password"
                    type={showPass ? 'text' : 'password'}
                    autoComplete="current-password"
                    value={password}
                    onChange={e => setPassword(e.target.value)}
                    placeholder="Enter your password"
                    className={`${inputCls} pl-10 pr-10`}
                  />
                  <button
                    type="button"
                    onClick={() => setShowPass(!showPass)}
                    aria-label={showPass ? 'Hide password' : 'Show password'}
                    aria-pressed={showPass}
                    className="absolute right-3 top-1/2 -translate-y-1/2 text-gray-400 hover:text-gray-600 cursor-pointer transition-colors duration-200"
                  >
                    {showPass ? <EyeOff size={16} /> : <Eye size={16} />}
                  </button>
                </div>
              </div>
              <div className="flex justify-end">
                <button type="button" onClick={() => { setShowForgot(true); setForgotStep('email'); }} className="text-sm font-medium cursor-pointer text-[#007BFF] hover:opacity-80 transition-opacity duration-200">
                  Forgot password?
                </button>
              </div>
              <button
                type="submit"
                disabled={loading}
                className="w-full py-3 rounded-lg text-white font-semibold text-sm bg-[#007BFF] shadow-md shadow-blue-500/25 transition-all duration-200 hover:opacity-90 active:scale-[0.98] flex items-center justify-center gap-2 cursor-pointer disabled:opacity-60 disabled:cursor-not-allowed"
              >
                {loading ? (
                  <>
                    <div className="w-4 h-4 border-2 border-white/30 border-t-white rounded-full animate-spin" />
                    Signing in...
                  </>
                ) : 'Login'}
              </button>
            </form>

            {/* Dev-only helper, muted and below the form so it does not push the real form down */}
            {import.meta.env.DEV && (
              <div className="mt-5 pt-4 border-t border-dashed border-gray-200 flex flex-wrap items-center gap-2 text-xs text-gray-400">
                <span className="font-medium">DEV</span>
                <button type="button" onClick={() => fillCredential('admin')} className="px-2 py-1 rounded-md border border-gray-200 text-gray-500 hover:border-blue-400 hover:text-blue-600 cursor-pointer transition-colors duration-200">
                  Quick fill admin
                </button>
                <span>uses VITE_DEV_ADMIN_EMAIL / _PASSWORD</span>
              </div>
            )}
          </div>

          <p className="text-center text-xs text-gray-400 mt-4">
            Testiva Admin · AI-Powered IELTS & PTE Preparation
          </p>
        </div>
      </div>

      {showForgot && (
        <div
          className="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4"
          onKeyDown={e => { if (e.key === 'Escape') resetForgot(); }}
        >
          <div role="dialog" aria-modal="true" aria-labelledby="forgot-title" className="bg-white rounded-2xl shadow-xl p-6 w-full max-w-sm">
            <div className="flex items-center justify-between mb-4">
              <h3 id="forgot-title" className="font-semibold text-[#1A1A1A]">Reset Password</h3>
              <button type="button" onClick={resetForgot} aria-label="Close" className="text-gray-400 hover:text-gray-600 cursor-pointer p-1 rounded-lg hover:bg-gray-100 transition-colors duration-200">
                <X size={18} />
              </button>
            </div>

            {forgotError && (
              <p role="alert" className="text-sm text-red-600 mb-3">{forgotError}</p>
            )}

            {forgotStep === 'done' ? (
              <div className="text-center py-4">
                <CheckCircle2 size={40} className="mx-auto mb-3 text-[#28A745]" />
                <p className="font-medium text-sm text-[#1A1A1A]">Password updated</p>
                <p className="text-xs text-gray-400 mt-1">You can sign in with your new password.</p>
                <button type="button" onClick={resetForgot} className="mt-4 text-sm font-medium cursor-pointer text-[#007BFF] hover:opacity-80 transition-opacity duration-200">Close</button>
              </div>
            ) : forgotStep === 'email' ? (
              <form onSubmit={handleForgotSendOtp} className="space-y-4">
                <p className="text-sm text-gray-500">Enter your admin email. We will send a one-time OTP.</p>
                <input
                  type="email"
                  autoFocus
                  autoComplete="email"
                  aria-label="Admin email"
                  value={forgotEmail}
                  onChange={e => setForgotEmail(e.target.value)}
                  placeholder="admin@example.com"
                  className={`${inputCls} px-4`}
                />
                <button type="submit" disabled={forgotLoading} className={modalBtnCls}>
                  {forgotLoading ? 'Sending…' : 'Send OTP'}
                </button>
              </form>
            ) : forgotStep === 'otp' ? (
              <form onSubmit={handleForgotVerifyOtp} className="space-y-4">
                <p className="text-sm text-gray-500">Enter the OTP sent to {forgotEmail}</p>
                <input
                  type="text"
                  inputMode="numeric"
                  autoFocus
                  autoComplete="one-time-code"
                  aria-label="One-time code"
                  value={forgotOtp}
                  onChange={e => setForgotOtp(e.target.value)}
                  placeholder="4-digit OTP"
                  className={`${inputCls} px-4`}
                />
                <button type="submit" disabled={forgotLoading} className={modalBtnCls}>
                  {forgotLoading ? 'Verifying…' : 'Verify OTP'}
                </button>
                <button type="button" onClick={handleResendOtp} disabled={forgotLoading} className="w-full text-sm cursor-pointer text-[#007BFF] hover:opacity-80 transition-opacity duration-200 disabled:opacity-50 disabled:cursor-not-allowed">
                  Resend OTP
                </button>
              </form>
            ) : (
              <form onSubmit={handleForgotResetPassword} className="space-y-4">
                <p className="text-sm text-gray-500">Choose a new password</p>
                <input
                  type="password"
                  autoFocus
                  autoComplete="new-password"
                  aria-label="New password"
                  value={forgotPassword}
                  onChange={e => setForgotPassword(e.target.value)}
                  placeholder="New password"
                  className={`${inputCls} px-4`}
                />
                <button type="submit" disabled={forgotLoading} className={modalBtnCls}>
                  {forgotLoading ? 'Saving…' : 'Reset password'}
                </button>
              </form>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
