import test from 'node:test';
import assert from 'node:assert/strict';
import { sendOtpEmail, sendPreferenceChangeEmail } from '../../src/email_templates/email.service.js';

const envKeys = [
  'NODE_ENV',
  'ALLOW_DEV_OTP',
  'BREVO_API_KEY',
  'BREVO_SENDER_EMAIL',
  'BREVO_SENDER_NAME',
];

const withEmailEnvironment = async ({ env, fetchImpl }, run) => {
  const previousEnv = new Map(envKeys.map((key) => [key, process.env[key]]));
  const previousFetch = globalThis.fetch;
  const previousConsole = {
    error: console.error,
    warn: console.warn,
  };

  for (const key of envKeys) {
    if (Object.hasOwn(env, key)) {
      process.env[key] = env[key];
    } else {
      delete process.env[key];
    }
  }

  globalThis.fetch = fetchImpl;
  console.error = () => {};
  console.warn = () => {};

  try {
    return await run();
  } finally {
    for (const [key, value] of previousEnv) {
      if (value === undefined) {
        delete process.env[key];
      } else {
        process.env[key] = value;
      }
    }
    globalThis.fetch = previousFetch;
    console.error = previousConsole.error;
    console.warn = previousConsole.warn;
  }
};

test('sends email through Brevo using configured credentials and default sender name', async () => {
  let requestUrl;
  let requestOptions;

  await withEmailEnvironment({
    env: {
      NODE_ENV: 'test',
      BREVO_API_KEY: 'test-api-key',
      BREVO_SENDER_EMAIL: 'verified@example.test',
      BREVO_SENDER_NAME: '',
    },
    fetchImpl: async (url, options) => {
      requestUrl = url;
      requestOptions = options;
      return { ok: true, status: 201 };
    },
  }, async () => {
    await sendPreferenceChangeEmail({
      adminEmail: 'admin@example.test',
      userName: 'Test Student',
      userEmail: 'student@example.test',
      currentPreference: 'IELTS',
      targetPreference: 'PTE',
      feedback: 'Please update my exam preference.',
    });
  });

  assert.equal(requestUrl, 'https://api.brevo.com/v3/smtp/email');
  assert.equal(requestOptions.method, 'POST');
  assert.equal(requestOptions.headers['api-key'], 'test-api-key');
  assert.equal(requestOptions.headers['content-type'], 'application/json');

  const payload = JSON.parse(requestOptions.body);
  assert.deepEqual(payload.sender, { name: 'Testiva', email: 'verified@example.test' });
  assert.deepEqual(payload.to, [{ email: 'admin@example.test' }]);
  assert.equal(payload.subject, '🚨 Testiva: Preference Change Request Received - Test Student');
  assert.match(payload.htmlContent, /Please update my exam preference\./);
});

test('returns the development OTP only when Brevo configuration is missing in development', async () => {
  let fetchCalled = false;
  const result = await withEmailEnvironment({
    env: {
      NODE_ENV: 'development',
      ALLOW_DEV_OTP: 'true',
      BREVO_SENDER_EMAIL: 'verified@example.test',
    },
    fetchImpl: async () => {
      fetchCalled = true;
      return { ok: true, status: 201 };
    },
  }, () => sendOtpEmail({ email: 'student@example.test', otp: '123456' }));

  assert.equal(fetchCalled, false);
  assert.deepEqual(result, { sent: false, emailSent: false, devOtp: '123456' });
});

test('returns the development OTP for Brevo 401 and 403 responses only', async () => {
  for (const status of [401, 403]) {
    const result = await withEmailEnvironment({
      env: {
        NODE_ENV: 'development',
        ALLOW_DEV_OTP: 'true',
        BREVO_API_KEY: 'test-api-key',
        BREVO_SENDER_EMAIL: 'verified@example.test',
      },
      fetchImpl: async () => ({ ok: false, status }),
    }, () => sendOtpEmail({ email: 'student@example.test', otp: '123456' }));

    assert.equal(result.emailSent, false);
    assert.equal(result.devOtp, '123456');
  }
});

test('does not return a development OTP for other errors or outside development', async () => {
  const baseEnv = {
    ALLOW_DEV_OTP: 'true',
    BREVO_API_KEY: 'test-api-key',
    BREVO_SENDER_EMAIL: 'verified@example.test',
  };

  await withEmailEnvironment({
    env: { ...baseEnv, NODE_ENV: 'development' },
    fetchImpl: async () => ({ ok: false, status: 500 }),
  }, async () => {
    await assert.rejects(
      sendOtpEmail({ email: 'student@example.test', otp: '123456' }),
      { message: 'Could not send OTP. Please try again.' },
    );
  });

  await withEmailEnvironment({
    env: { ...baseEnv, NODE_ENV: 'production' },
    fetchImpl: async () => ({ ok: false, status: 401 }),
  }, async () => {
    await assert.rejects(
      sendOtpEmail({ email: 'student@example.test', otp: '123456' }),
      { message: 'Could not send OTP. Please try again.' },
    );
  });
});
