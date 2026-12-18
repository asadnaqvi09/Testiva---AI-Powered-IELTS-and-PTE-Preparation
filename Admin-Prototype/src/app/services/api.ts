/** Dev: relative `/api/v1` (Vite proxy). Prod/Vercel: set `VITE_API_BASE`. */
function resolveApiBase(): string {
  const raw = String(import.meta.env.VITE_API_BASE || '').trim();
  if (!raw) return '/api/v1';
  let url = raw.replace(/\/+$/, '');
  if (!url.includes('/api/v1')) {
    url = `${url}/api/v1`;
  }
  return url;
}

const BASE = resolveApiBase();

  export function getAccessToken(): string | null {
    return localStorage.getItem('accessToken');
  }

  export function getRefreshToken(): string | null {
    return localStorage.getItem('refreshToken');
  }

  export function setTokens(access: string, refresh: string) {
    localStorage.setItem('accessToken', access);
    localStorage.setItem('refreshToken', refresh);
  }

  export function clearTokens() {
    localStorage.removeItem('accessToken');
    localStorage.removeItem('refreshToken');
  }

  export async function apiFetch<T = any>(
    endpoint: string,
    options: RequestInit = {},
  ): Promise<T> {
    const token = getAccessToken();
    const headers: Record<string, string> = {
      ...(options.headers as Record<string, string> || {}),
    };

    if (token) {
      headers['Authorization'] = `Bearer ${token}`;
    }
    if (!(options.body instanceof FormData)) {
      headers['Content-Type'] = 'application/json';
    }

    let res: Response;
    try {
      res = await fetch(`${BASE}${endpoint}`, { ...options, headers });
    } catch (fetchErr) {
      throw new Error(
        `Backend unreachable (${BASE}). Check VITE_API_BASE / Render service / local proxy.`,
      );
    }

    if (res.status === 401) {
      const refreshed = await tryRefreshToken();
      if (refreshed) {
        headers['Authorization'] = `Bearer ${getAccessToken()}`;
        const retryRes = await fetch(`${BASE}${endpoint}`, { ...options, headers });
        const retryText = await retryRes.text();
        let retryData: any = {};
        try {
          retryData = retryText ? JSON.parse(retryText) : {};
        } catch {
          throw new Error(`Backend returned invalid JSON (status ${retryRes.status}).`);
        }
        if (!retryRes.ok) throw { status: retryRes.status, ...retryData };
        return retryData as T;
      }
      clearTokens();
      window.location.href = '/login';
      throw new Error('Session expired');
    }

    const text = await res.text();
    let data: any;
    try {
      data = text ? JSON.parse(text) : {};
    } catch {
      throw new Error(`Backend returned invalid JSON (status ${res.status}). Is the server running?`);
    }

    if (!res.ok) {
      const err: any = new Error(data.message || `API Error (${res.status})`);
      err.status = res.status;
      err.data = data;
      throw err;
    }
    return data as T;
  }

  // Refresh tokens rotate, so parallel 401s must share one refresh call or the losers log the admin out.
  let refreshInFlight: Promise<boolean> | null = null;
  function tryRefreshToken(): Promise<boolean> {
    refreshInFlight ??= doRefreshToken().finally(() => { refreshInFlight = null; });
    return refreshInFlight;
  }

  async function doRefreshToken(): Promise<boolean> {
    const refresh = getRefreshToken();
    if (!refresh) return false;
    try {
      const res = await fetch(`${BASE}/auth/refresh-token`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ refreshToken: refresh }),
      });
      if (!res.ok) return false;
      const data = await res.json();
      if (data.success && data.accessToken && data.refreshToken) {
        setTokens(data.accessToken, data.refreshToken);
        return true;
      }
      return false;
    } catch {
      return false;
    }
  }

  // This is a comment (L2): several auth helpers below are unused by Admin UI pages
  // (register / google / refresh export / logout-all / FCM / preference-request).
  // Kept for shared-client parity; Login uses loginAPI only.
  export async function registerAPI(body: any) {
    return apiFetch('/auth/register', {
      method: 'POST',
      body: JSON.stringify(body),
    });
  }

  export async function loginAPI(email: string, password: string) {
    return apiFetch<{
      success: boolean;
      accessToken: string;
      refreshToken: string;
      expiresIn: string;
      user: {
        id: string;
        full_name: string;
        email: string;
        role: string;
        subscription: string;
        preference: string | null;
      };
    }>('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ email, password }),
    });
  }

  export async function verifyOtpAPI(email: string, otp: string, type: 'register' | 'reset' = 'reset') {
    return apiFetch('/auth/verify-otp', {
      method: 'POST',
      body: JSON.stringify({ email, otp, type }),
    });
  }

  export async function resendOtpAPI(email: string, type: 'register' | 'reset' = 'reset') {
    return apiFetch('/auth/resend-otp', {
      method: 'POST',
      body: JSON.stringify({ email, type }),
    });
  }

  export async function forgotPasswordAPI(email: string) {
    return apiFetch('/auth/forgot-password', {
      method: 'POST',
      body: JSON.stringify({ email }),
    });
  }

  export async function resetPasswordAPI(body: { email: string; new_password: string }) {
    return apiFetch('/auth/reset-password', {
      method: 'POST',
      body: JSON.stringify(body),
    });
  }

  export async function googleAuthAPI(idToken: string) {
    return apiFetch('/auth/google', {
      method: 'POST',
      body: JSON.stringify({ token: idToken }),
    });
  }

  export async function refreshTokenAPI(refreshToken: string) {
    return apiFetch('/auth/refresh-token', {
      method: 'POST',
      body: JSON.stringify({ refreshToken }),
    });
  }

  export async function logoutAPI(refreshToken: string) {
    return apiFetch('/auth/logout', {
      method: 'POST',
      body: JSON.stringify({ refreshToken }),
    });
  }

  export async function logoutAllDevicesAPI(refreshToken: string) {
    return apiFetch('/auth/logout-all', {
      method: 'POST',
      body: JSON.stringify({ refreshToken }),
    });
  }

  export async function setUserPreferenceAPI(preference: string, targetUserId?: string) {
    return apiFetch('/auth/user/preferences', {
      method: 'POST',
      body: JSON.stringify({ preference, targetUserId }),
    });
  }

  export async function getUserProfileAPI() {
    return apiFetch<{
      success: boolean;
      user: any;
    }>('/user/profile');
  }

  export async function updateUserProfileAPI(body: { full_name?: string; bio?: string }) {
    return apiFetch<{
      success: boolean;
      message: string;
      user: any;
    }>('/user/profile', {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  // Theme + notification filter prefs (server-backed; L7 quiet hours may include strings)
  export async function updateUserSettingsAPI(body: {
    theme?: string;
    notif_prefs?: Record<string, boolean | string>;
  }) {
    return apiFetch<{
      success: boolean;
      message: string;
      user: any;
    }>('/user/settings', {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  export async function getAdminAnalyticsAPI() {
    return apiFetch<{
      success: boolean;
      data: any;
    }>('/admin/analytics');
  }

  export async function adminSearchAPI(q: string) {
    return apiFetch<{
      success: boolean;
      data: {
        users: Array<{ id: string; label: string; sub?: string; type: string; path: string }>;
        mocks: Array<{ id: string; label: string; sub?: string; type: string; path: string }>;
        prep: Array<{ id: string; label: string; sub?: string; type: string; path: string }>;
        posts: Array<{ id: string; label: string; sub?: string; type: string; path: string }>;
      };
    }>(`/admin/search?q=${encodeURIComponent(q)}`);
  }

  // This is a comment: admin attempt inspector
  export async function getProgressResultAPI(attemptId: string) {
    return apiFetch<{ success: boolean; data: any }>(`/progress/result/${attemptId}`);
  }

  export async function getPaymentPlansAPI() {
    return apiFetch<{
      success: boolean;
      data: Array<{
        plan: string;
        label: string;
        price?: number;
        price_label: string;
        currency?: string;
        unlocked_exam: string;
        subscription: string;
        desc?: string;
      }>;
      safepay_configured?: boolean;
    }>('/payments/plans');
  }

  /** L6 — Admin payment_events ledger */
  export async function getPaymentEventsAPI(params?: {
    page?: number;
    limit?: number;
    user_id?: string;
    plan?: string;
  }) {
    const q = new URLSearchParams();
    if (params?.page) q.set('page', String(params.page));
    if (params?.limit) q.set('limit', String(params.limit));
    if (params?.user_id) q.set('user_id', params.user_id);
    if (params?.plan) q.set('plan', params.plan);
    const qs = q.toString();
    return apiFetch<{
      success: boolean;
      data: {
        items: Array<{
          id: string;
          user_id: string | null;
          full_name?: string;
          email?: string;
          plan: string;
          amount_total: number | null;
          currency: string | null;
          status: string;
          stripe_session_id?: string | null;
          provider?: string | null;
          reference_id?: string | null;
          refunded_amount?: number | null;
          refund_type?: string | null;
          refunded_at?: string | null;
          created_at: string;
        }>;
        meta: { page: number; limit: number; total: number; total_pages: number };
      };
    }>(`/admin/payment-events${qs ? `?${qs}` : ''}`);
  }

  export type RefundPreview = {
    payment_id: string;
    reference_id: string | null;
    user: { id: string | null; full_name?: string; email?: string };
    plan: string;
    provider: string | null;
    status: string;
    amount_total: number | null;
    amount_label: string;
    currency: string | null;
    paid_at: string;
    days_elapsed: number;
    refundable_online: boolean;
    eligible: boolean;
    refund_type: 'full' | 'half' | null;
    refund_amount: number;
    refund_amount_label: string;
    access_effect: string | null;
    blocked_reason: string | null;
  };

  /** Refund modal data: who, when, how many days, Full/Half amount, access effect. */
  export async function getRefundPreviewAPI(paymentId: string) {
    return apiFetch<{ success: boolean; data: RefundPreview }>(
      `/payments/admin/${encodeURIComponent(paymentId)}/refund-preview`,
    );
  }

  /** Executes the refund (Full or Half is decided by the server from the payment date). */
  export async function refundPaymentAPI(paymentId: string, reason?: string) {
    return apiFetch<{
      success: boolean;
      message?: string;
      data: {
        payment_id: string;
        status: string;
        refund_type: string;
        refunded_amount: number;
        access_after: { subscription: string; unlocked_exam: string | null } | null;
        already_processed: boolean;
      };
    }>(`/payments/admin/${encodeURIComponent(paymentId)}/refund`, {
      method: 'POST',
      body: JSON.stringify({ reason: reason || '' }),
    });
  }

  /** L4 — Bull sync-tests queue depth */
  export async function getSyncQueueStatsAPI() {
    return apiFetch<{
      success: boolean;
      data: {
        queue: string;
        counts: Record<string, number>;
        failed: Array<{ id: string; failedReason?: string }>;
      };
    }>('/admin/queues/sync-tests');
  }

  export async function changeUserPasswordAPI(body: any) {
    return apiFetch<{
      success: boolean;
      message: string;
      user: any;
    }>('/user/password', {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  export async function uploadUserAvatarAPI(file: File) {
    const fd = new FormData();
    fd.append('avatar', file);
    return apiFetch<{
      success: boolean;
      message: string;
      user: any;
    }>('/user/avatar', {
      method: 'POST',
      body: fd,
    });
  }

  export async function updateFcmTokenAPI(fcm_token: string) {
    return apiFetch('/user/fcm-token', {
      method: 'PUT',
      body: JSON.stringify({ fcm_token }),
    });
  }

  export async function requestPreferenceChangeAPI(feedback: string, targetPreference: 'IELTS' | 'PTE') {
    return apiFetch<{
      success: boolean;
      message: string;
    }>('/user/request-preference-change', {
      method: 'POST',
      body: JSON.stringify({ feedback, targetPreference }),
    });
  }

  export async function getDashboardStats() {
    return apiFetch<{
      success: boolean;
      data: any;
    }>('/admin/stats');
  }

  export async function getAllUsersAPI(params: {
    page?: number;
    limit?: number;
    search?: string;
    subscription?: string;
    preference?: string;
  } = {}) {
    const q = new URLSearchParams();
    if (params.page) q.set('page', String(params.page));
    if (params.limit) q.set('limit', String(params.limit));
    if (params.search) q.set('search', params.search);
    if (params.subscription) q.set('subscription', params.subscription);
    if (params.preference) q.set('preference', params.preference);

    return apiFetch<{
      success: boolean;
      message: string;
      count: number;
      totalUsers: number;
      page: number;
      totalPages: number;
      data: any[];
    }>(`/admin/users?${q}`);
  }

  export async function updateUserSubscriptionAPI(
    targetID: string,
    newSubscription: string,
    unlocked_exam?: string | null,
  ) {
    const body: Record<string, unknown> = { targetID, newSubscription };
    if (unlocked_exam !== undefined) {
      body.unlocked_exam = unlocked_exam;
    }
    return apiFetch<{
      success: boolean;
      message: string;
      data: any;
    }>('/admin/users/subscription', {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  // This is a comment: admin create student
  export async function createAdminUserAPI(body: {
    full_name: string;
    email: string;
    password: string;
    preference?: string;
    subscription?: string;
  }) {
    return apiFetch<{ success: boolean; message: string; data: any }>('/admin/users', {
      method: 'POST',
      body: JSON.stringify(body),
    });
  }

  // This is a comment: admin delete student
  export async function deleteAdminUserAPI(userId: string) {
    return apiFetch<{ success: boolean; message: string; data: { id: string } }>(
      `/admin/users/${userId}`,
      { method: 'DELETE' },
    );
  }

  export async function getPreferenceRequestsAPI() {
    return apiFetch<{
      success: boolean;
      data: {
        items: Array<{
          request_id: string;
          user_id: string;
          full_name?: string;
          email?: string;
          current_preference?: string;
          target_preference?: string | null;
          message?: string;
          created_at?: string;
        }>;
      };
    }>('/admin/preference-requests');
  }

  export async function approvePreferenceRequestAPI(body: {
    request_id: string;
    user_id: string;
    target_preference: 'IELTS' | 'PTE';
  }) {
    return apiFetch<{ success: boolean; message: string; data: any }>(
      '/admin/preference-requests/approve',
      { method: 'POST', body: JSON.stringify(body) },
    );
  }

  export async function fetchAllTests(page = 1, limit = 20, exam_type?: string) {
    const params = new URLSearchParams({ page: String(page), limit: String(limit) });
    if (exam_type) params.set('exam_type', exam_type);
    return apiFetch<{
      success: boolean;
      count: number;
      data: any[];
    }>(`/content/test/all-tests?${params}`);
  }

  export async function fetchAdminMocks(params: {
    page?: number;
    limit?: number;
    search?: string;
    exam_type?: string;
  } = {}) {
    const q = new URLSearchParams();
    q.set('page', String(params.page ?? 1));
    q.set('limit', String(params.limit ?? 50));
    if (params.search) q.set('search', params.search);
    if (params.exam_type && params.exam_type !== 'All') q.set('exam_type', params.exam_type);
    return apiFetch<{
      success: boolean;
      cached?: boolean;
      page: number;
      limit: number;
      count: number;
      data: any[];
    }>(`/content/test/admin/mocks?${q}`);
  }

  export async function getTestById(id: string) {
    return apiFetch<{
      success: boolean;
      data: any;
    }>(`/content/test/${id}`);
  }

  export async function createFullTest(body: any) {
    return apiFetch<{
      success: boolean;
      data: { id: string; display_id?: string; title: string };
    }>('/content/test/create-full-test', {
      method: 'POST',
      body: JSON.stringify(body),
    });
  }

  export async function upsertTestNested(id: string, body: unknown) {
    return apiFetch<{
      success: boolean;
      data: Record<string, unknown>;
    }>(`/content/test/${id}/nested`, {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  export async function getTestPreview(id: string) {
    return apiFetch<{
      success: boolean;
      data: Record<string, unknown>;
    }>(`/content/test/${id}/preview`);
  }

  export async function uploadTestAsset(file: File) {
    const fd = new FormData();
    fd.append('file', file);
    return apiFetch<{
      success: boolean;
      data: { url: string; public_id: string };
    }>('/content/test/mocks/assets', {
      method: 'POST',
      body: fd,
    });
  }

  export async function updateTestHeader(id: string, body: any) {
    return apiFetch('/content/test/header/' + id, {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  export async function addQuestionToSection(body: any) {
    return apiFetch('/content/test/questions', {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  export async function updateQuestion(id: string, body: any) {
    return apiFetch('/content/test/questions/' + id, {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  export async function deleteQuestionAPI(id: string) {
    return apiFetch('/content/test/questions/' + id, { method: 'DELETE' });
  }

  export async function deleteTestAPI(id: string) {
    return apiFetch('/content/test/' + id, { method: 'DELETE' });
  }

  export async function adminGetPosts(params: {
    page?: number;
    topic_tag?: string;
    filter?: string;
    search?: string;
  } = {}) {
    const q = new URLSearchParams();
    if (params.page) q.set('page', String(params.page));
    if (params.topic_tag && params.topic_tag !== 'All') q.set('topic_tag', params.topic_tag);
    if (params.filter) q.set('filter', params.filter);
    if (params.search) q.set('search', params.search);
    return apiFetch<{
      success: boolean;
      data: any[];
      stats: any;
      meta: { page: number; limit: number; total: number; totalPages: number };
    }>(`/community/admin/posts?${q}`);
  }

  export async function adminFlagPost(postId: string, reason?: string) {
    return apiFetch(`/community/admin/posts/${postId}/flag`, {
      method: 'POST',
      body: JSON.stringify({ reason: reason || '' }),
    });
  }

  export async function adminUnflagPost(postId: string) {
    return apiFetch(`/community/admin/posts/${postId}/unflag`, {
      method: 'POST',
      body: JSON.stringify({}),
    });
  }

  export async function adminDeletePost(postId: string, reason?: string) {
    return apiFetch(`/community/admin/posts/${postId}`, {
      method: 'DELETE',
      body: JSON.stringify({ reason: reason || '' }),
    });
  }

  export async function getPrepLessons(filters?: {
    test_type?: string;
    section?: string;
    search?: string;
  }) {
    const q = new URLSearchParams();
    if (filters?.test_type) q.set('test_type', filters.test_type);
    if (filters?.section) q.set('section', filters.section);
    if (filters?.search) q.set('search', filters.search);
    return apiFetch<{
      success: boolean;
      count: number;
      data: any[];
    }>(`/content/preparations?${q}`);
  }

  export async function getPrepDetails(id: string) {
    return apiFetch<{
      success: boolean;
      data: any;
    }>(`/content/preparations/lesson/${id}`);
  }

  export async function createPrepLesson(body: any) {
    return apiFetch<{
      success: boolean;
      message: string;
      data: { id: string };
    }>('/content/preparations/create-lesson', {
      method: 'POST',
      body: JSON.stringify(body),
    });
  }

  export async function updatePrepLesson(id: string, body: any) {
    return apiFetch('/content/preparations/lesson/' + id, {
      method: 'PUT',
      body: JSON.stringify(body),
    });
  }

  export async function deletePrepLesson(id: string) {
    return apiFetch('/content/preparations/lesson/' + id, { method: 'DELETE' });
  }

  export async function uploadPrepPdf(file: File) {
    const fd = new FormData();
    fd.append('file', file);
    return apiFetch<{
      success: boolean;
      data: {
        file_url: string;   // ← it's data.file_url, not root .url
        file_name: string;
        file_size: number;
        file_type: string;
      };
      message: string;
    }>('/content/preparations/upload-pdf', {
      method: 'POST',
      body: fd,
    });
  }

  export interface AdminNotification {
    id: string;
    type: string;
    title: string;
    message: string;
    is_read: boolean;
    created_at: string;
    post_id?: string;
    comment_id?: string;
    sender?: {
      id: string;
      full_name: string;
      avatar_url: string;
    };
  }

  export async function fetchNotificationsAPI(limit = 20, offset = 0) {
    const res = await apiFetch<{
      success: boolean;
      data?: { items?: AdminNotification[]; unread_count?: number };
      notifications?: AdminNotification[];
      unreadCount?: number;
    }>(`/notifications?limit=${limit}&offset=${offset}`);
    // This is a comment: prefer data.items, fall back to legacy notifications
    const items = res.data?.items ?? res.notifications ?? [];
    return { ...res, notifications: items, unreadCount: res.data?.unread_count ?? res.unreadCount ?? 0 };
  }

  export async function fetchUnreadCountAPI() {
    const res = await apiFetch<{
      success: boolean;
      data?: { unread_count?: number };
      unreadCount?: number;
    }>('/notifications/unread-count');
    return {
      ...res,
      unreadCount: res.data?.unread_count ?? res.unreadCount ?? 0,
    };
  }

  export async function markNotificationReadAPI(id: string) {
    const res = await apiFetch<{
      success: boolean;
      data?: { item?: AdminNotification; unread_count?: number };
      notification?: AdminNotification;
      unreadCount?: number;
    }>(`/notifications/${id}/read`, { method: 'PATCH' });
    return {
      ...res,
      notification: res.data?.item ?? res.notification,
      unreadCount: res.data?.unread_count ?? res.unreadCount ?? 0,
    };
  }

  export async function markAllNotificationsReadAPI() {
    const res = await apiFetch<{
      success: boolean;
      message: string;
      data?: { unread_count?: number };
      unreadCount?: number;
    }>('/notifications/read-all', { method: 'PATCH' });
    return { ...res, unreadCount: res.data?.unread_count ?? res.unreadCount ?? 0 };
  }

  export async function deleteNotificationAPI(id: string) {
    const res = await apiFetch<{
      success: boolean;
      message: string;
      data?: { unread_count?: number };
      unreadCount?: number;
    }>(`/notifications/${id}`, { method: 'DELETE' });
    return { ...res, unreadCount: res.data?.unread_count ?? res.unreadCount ?? 0 };
  }