import { registerOtpTemplate } from './templates/registerOTP.js';
import { resetOtpTemplate } from './templates/resetOTP.js';
import { postFlaggedTemplate } from './templates/postFlagged.js';
import { preferenceChangeRequestTemplate } from './templates/preferenceChangeRequest.js';

const BREVO_API_URL = 'https://api.brevo.com/v3/smtp/email';
const OTP_SEND_FAILED_MESSAGE = 'Could not send OTP. Please try again.';

const isDevOtpFallbackEnabled = () =>
  process.env.NODE_ENV === 'development' &&
  String(process.env.ALLOW_DEV_OTP || '').trim().toLowerCase() === 'true';

const isOtpFallbackError = (error) =>
  error?.code === 'BREVO_CONFIG' ||
  [401, 403].includes(Number(error?.status));

const getBrevoConfig = () => {
  const apiKey = String(process.env.BREVO_API_KEY || '').trim();
  const senderEmail = String(process.env.BREVO_SENDER_EMAIL || '').trim();
  const senderName = String(process.env.BREVO_SENDER_NAME || '').trim() || 'Testiva';

  if (!apiKey || !senderEmail) {
    const error = new Error('Brevo email configuration is missing');
    error.code = 'BREVO_CONFIG';
    throw error;
  }

  return { apiKey, senderEmail, senderName };
};

const emailTemplates = {
  register: {
    subject: 'Verify Your Account',
    template: registerOtpTemplate,
  },
  reset: {
    subject: 'Your Testiva Password Reset Code',
    template: resetOtpTemplate,
  },
  postFlagged: {
    subject: 'Community Post Moderation Notice',
    template: postFlaggedTemplate,
  },
  preferenceChange: {
    subject: '🚨 Testiva: Preference Change Request Received',
    template: preferenceChangeRequestTemplate,
  }
};

const sendEmail = async ({ to, subject, html }) => {
  const { apiKey, senderEmail, senderName } = getBrevoConfig();
  const response = await fetch(BREVO_API_URL, {
    method: 'POST',
    headers: {
      accept: 'application/json',
      'api-key': apiKey,
      'content-type': 'application/json',
    },
    body: JSON.stringify({
      sender: { name: senderName, email: senderEmail },
      to: [{ email: to }],
      subject,
      htmlContent: html,
    }),
  });

  if (!response.ok) {
    const error = new Error(`Brevo email request failed with status ${response.status}`);
    error.code = [401, 403].includes(response.status) ? 'BREVO_AUTH' : 'BREVO_API';
    error.status = response.status;
    throw error;
  }
};

export const sendOtpEmail = async ({ email, otp, type = 'register' }) => {
  const emailConfig = emailTemplates[type];
  if (!emailConfig) {
    throw new Error('Invalid email template type');
  }
  const html = emailConfig.template(otp);
  try {
    await sendEmail({
      to: email,
      subject: emailConfig.subject,
      html,
    });
    return { sent: true };
  } catch (error) {
    console.error('[EMAIL ERROR] Failed to send OTP email:', error.message);

    if (isDevOtpFallbackEnabled() && isOtpFallbackError(error)) {
      console.warn('[EMAIL] Returning DEV OTP because Brevo configuration or authentication failed.');
      return { sent: false, emailSent: false, devOtp: String(otp) };
    }

    throw new Error(OTP_SEND_FAILED_MESSAGE);
  }
};

export const sendPostFlaggedEmail = async ({ email, userName, postTitle, adminFeedback }) => {
  const emailConfig = emailTemplates.postFlagged;
  const html = emailConfig.template({ userName, postTitle, adminFeedback, });
  await sendEmail({
    to: email,
    subject: emailConfig.subject,
    html,
  });
};

export const sendPreferenceChangeEmail = async ({ adminEmail, userName, userEmail, currentPreference, targetPreference, feedback }) => {
  const emailConfig = emailTemplates.preferenceChange;
  const html = emailConfig.template({ userName, userEmail, currentPreference, targetPreference, feedback });
  await sendEmail({
    to: adminEmail,
    subject: `${emailConfig.subject} - ${userName}`,
    html,
  });
};
