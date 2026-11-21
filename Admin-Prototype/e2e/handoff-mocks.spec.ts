import { test, expect } from '@playwright/test';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const BACKEND_ROOT = path.resolve(__dirname, '../../Backend');

type AdminSession = {
  accessToken: string;
  user: {
    id: string;
    name: string;
    email: string;
    role: 'admin';
    subscription?: string;
    preference?: string;
    theme?: string;
  };
};

function mintAdminSession(): AdminSession {
  const raw = execFileSync('node', ['scripts/mint_admin_token.js'], {
    cwd: BACKEND_ROOT,
    encoding: 'utf8',
  });
  const start = raw.indexOf('{"accessToken"');
  const end = raw.lastIndexOf('}');
  if (start < 0 || end < start) {
    throw new Error(`mint_admin_token produced no JSON: ${raw}`);
  }
  return JSON.parse(raw.slice(start, end + 1)) as AdminSession;
}

async function injectAdminSession(
  page: import('@playwright/test').Page,
  session: AdminSession,
) {
  await page.addInitScript((payload) => {
    localStorage.setItem('authUser', JSON.stringify(payload.user));
    localStorage.setItem('accessToken', payload.accessToken);
    localStorage.setItem('refreshToken', 'e2e-unused-refresh');
  }, session);
}

test.describe('Handoff real mocks (live API)', () => {
  test('Vite proxy reaches backend health', async ({ request }) => {
    const res = await request.get('/api/v1/health');
    expect(res.ok()).toBeTruthy();
    const body = await res.json();
    expect(body.success).toBe(true);
    expect(body.data?.status).toBe('ok');
  });

  test('admin mocks API returns exactly the 6 seeded packs', async ({ request }) => {
    const session = mintAdminSession();
    const res = await request.get('/api/v1/content/test/admin/mocks?page=1&limit=50', {
      headers: { Authorization: `Bearer ${session.accessToken}` },
    });
    expect(res.ok(), await res.text()).toBeTruthy();
    const body = await res.json();
    expect(body.success).toBe(true);

    const rows = (body.data || []) as Array<{ display_id?: string; title?: string }>;
    const ids = rows.map((r) => r.display_id).sort();
    expect(ids).toEqual(['pack_if', 'pack_il', 'pack_ir', 'pack_is', 'pack_iw', 'pack_pf']);

    const titles = rows.map((r) => r.title || '').join('\n');
    expect(titles).toContain('Northfield University Library');
    expect(titles).toContain('Cooling the Concrete Jungle');
    expect(titles).toContain('PTE Academic Full Mock — Set A');
  });

  test('Mocks page lists seeded handoff tests', async ({ page }) => {
    const session = mintAdminSession();
    await injectAdminSession(page, session);

    await page.goto('/mocks');
    await expect(page.getByRole('heading', { name: 'Mock Tests' })).toBeVisible({
      timeout: 20_000,
    });

    // Wait until loading finishes and seeded titles appear
    await expect(page.getByText(/6 tests/i)).toBeVisible({ timeout: 20_000 });
    await expect(page.getByText(/Northfield University Library/i)).toBeVisible();
    await expect(page.getByText(/Cooling the Concrete Jungle/i)).toBeVisible();
    await expect(page.getByText(/PTE Academic Full Mock/i)).toBeVisible();
    await expect(page.getByText(/IELTS Academic Full Mock — Set A/i)).toBeVisible();
  });
});
