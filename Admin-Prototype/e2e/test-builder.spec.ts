import { test, expect } from '@playwright/test';

/**
 * Inject a fake authenticated admin so builder UI is reachable without DB login.
 * API publish calls will fail with this token — these tests assert client-side gates only.
 */
async function seedAdminSession(page: import('@playwright/test').Page) {
  await page.addInitScript(() => {
    // Shape matches AuthUser (name, not full_name) so hydrate keeps admin session
    const fakeUser = {
      id: '00000000-0000-4000-8000-000000000099',
      name: 'E2E Admin',
      email: 'e2e-admin@testiva.local',
      role: 'admin',
      subscription: 'premium',
      preference: 'IELTS',
      theme: 'light',
    };
    localStorage.setItem('authUser', JSON.stringify(fakeUser));
    localStorage.setItem('accessToken', 'e2e-fake-access-token');
    localStorage.setItem('refreshToken', 'e2e-fake-refresh-token');
  });
}

async function openBuilder(page: import('@playwright/test').Page) {
  await seedAdminSession(page);
  await page.route('**/api/v1/**', async (route) => {
    const url = route.request().url();
    if (url.includes('/user/profile')) {
      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          success: true,
          user: {
            id: '00000000-0000-4000-8000-000000000099',
            full_name: 'E2E Admin',
            email: 'e2e-admin@testiva.local',
            role: 'admin',
            subscription: 'premium',
            preference: 'IELTS',
            theme: 'light',
          },
        }),
      });
      return;
    }
    // Block other APIs so builder UI tests stay client-side
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({ success: true, data: [] }),
    });
  });
  await page.goto('/test-builder');
  await expect(page.getByTestId('builder-title')).toBeVisible({ timeout: 20_000 });
}

test.describe('Test Builder validation', () => {
  test('blocks Next on Step 1 when title is empty', async ({ page }) => {
    await openBuilder(page);
    await page.getByTestId('builder-next').click();
    await expect(page.getByText(/enter a test title/i).first()).toBeVisible({ timeout: 5_000 });
    // Still on Initialization
    await expect(page.getByRole('heading', { name: 'Initialization' })).toBeVisible();
  });

  test('blocks Next on Step 2 when section has zero questions', async ({ page }) => {
    await openBuilder(page);
    await page.getByTestId('builder-title').fill('E2E Empty Section Guard');
    await page.getByTestId('builder-next').click();
    await expect(page.getByTestId('builder-step-2')).toBeVisible();
    await expect(page.getByTestId('builder-step2-errors')).toBeVisible();
    await expect(page.getByText(/Add at least one question/i).first()).toBeVisible();

    await page.getByTestId('builder-next').click();
    // Must remain on Section Builder
    await expect(page.getByTestId('builder-step-2')).toBeVisible();
    await expect(page.getByText(/Add at least one question/i).first()).toBeVisible();
  });

  test('allows Next after adding a complete Reading MCQ', async ({ page }) => {
    await openBuilder(page);
    await page.getByTestId('builder-title').fill('E2E Valid Reading Singular');

    await page.getByRole('button', { name: /Single Module Practice/i }).click();
    await page.getByRole('button', { name: /Reading/i }).first().click();
    await page.getByTestId('builder-next').click();
    await expect(page.getByTestId('builder-step-2')).toBeVisible();

    // Add MCQ
    await page.getByRole('button', { name: /Add Question/i }).click();
    await page.getByRole('button', { name: /^MCQ$/ }).click();
    const addConfirm = page.getByRole('button', { name: /^Add$/ });
    if (await addConfirm.isVisible()) await addConfirm.click();

    await page.getByPlaceholder('Enter question text...').fill('What is 2 + 2?');
    const optionInputs = page.locator('input[placeholder^="Option "]');
    await optionInputs.nth(0).fill('Three');
    await optionInputs.nth(1).fill('Four');
    await optionInputs.nth(2).fill('Five');
    await optionInputs.nth(3).fill('Six');
    await page.locator('select').first().selectOption('Four');

    await page.getByTestId('builder-next').click();
    await expect(page.getByRole('heading', { name: 'Mapping Review' })).toBeVisible({ timeout: 8_000 });
  });

  test('Step 4 shows errors and disables publish when questions missing', async ({ page }) => {
    await openBuilder(page);
    await page.getByTestId('builder-title').fill('E2E Publish Block');
    await page.getByRole('button', { name: /Single Module Practice/i }).click();
    await page.getByTestId('builder-next').click();

    await expect(page.getByTestId('builder-step2-errors')).toBeVisible();
    await expect(page.getByTestId('builder-publish')).toHaveCount(0);
    await expect(page.getByText(/Fix before Next|Add at least one question/i).first()).toBeVisible();
  });
});
