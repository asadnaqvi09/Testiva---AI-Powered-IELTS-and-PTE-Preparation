import pool from "../../config/db.js";
import bcrypt from "bcrypt";
import { markTokenVersion } from "../../utils/tokenRevocation.js";

const USER_FIELDS = `id,full_name,email,bio,avatar_url,role,subscription,preference,unlocked_exam,auth_provider,is_email_verified,token_version,last_login_at,created_at,updated_at,theme,notif_prefs`;

const DEFAULT_NOTIF_PREFS = {
  newUser: true,
  subChange: true,
  newPost: true,
  preferenceChange: true,
  // L7 quiet hours / digest (push gated in notification.service)
  quietHoursEnabled: false,
  quietStart: "22:00",
  quietEnd: "07:00",
  timezone: "Asia/Karachi",
  digestEnabled: false,
};

export const normalizeNotifPrefs = (prefs) => ({
  ...DEFAULT_NOTIF_PREFS,
  ...(prefs && typeof prefs === "object" ? prefs : {}),
});

export const findUserByEmail = async (email) => {
  const result = await pool.query(
    `SELECT ${USER_FIELDS}, password_hash FROM users WHERE LOWER(TRIM(email)) = LOWER(TRIM($1))`,
    [email]
  );
  return result.rows[0] || null;
};

export const findUserById = async (id) => {
  const result = await pool.query(
    `SELECT ${USER_FIELDS} FROM users WHERE id=$1`,
    [id]
  );
  return result.rows[0] || null;
};

export const createUser = async ({
  full_name,
  email,
  password_hash,
  auth_provider = "email",
  is_email_verified = true,
  subscription = "free",
  preference = null
}) => {
  const result = await pool.query(
    `INSERT INTO users (
      full_name,
      email,
      password_hash,
      auth_provider,
      is_email_verified,
      subscription,
      preference
     )
     VALUES ($1,$2,$3,$4,$5,$6,$7)
     RETURNING ${USER_FIELDS}`,
    [
      full_name,
      email,
      password_hash,
      auth_provider,
      is_email_verified,
      subscription,
      preference
    ]
  );
  return result.rows[0];
};

export const updateUserPreference = async (id, preference) => {
  const result = await pool.query(
    `UPDATE users SET preference=$1,updated_at=NOW()
     WHERE id=$2
     RETURNING ${USER_FIELDS}`,
    [preference, id]
  );
  return result.rows[0] || null;
};

export const getUserPreference = async (id) => {
  const result = await pool.query(
    `SELECT id,preference,subscription FROM users WHERE id=$1`,
    [id]
  );
  return result.rows[0] || null;
};

export const updateUserProfile = async (id, { full_name, bio }) => {
  const result = await pool.query(
    `UPDATE users SET full_name=$1,bio=$2,updated_at=NOW()
     WHERE id=$3
     RETURNING ${USER_FIELDS}`,
    [full_name, bio, id]
  );
  return result.rows[0] || null;
};

// Persist theme + TopBar notification preference filters
export const updateUserUiSettings = async (id, { theme, notif_prefs }) => {
  const result = await pool.query(
    `UPDATE users
     SET theme = COALESCE($2, theme),
         notif_prefs = COALESCE($3::jsonb, notif_prefs),
         updated_at = NOW()
     WHERE id = $1
     RETURNING ${USER_FIELDS}`,
    [
      id,
      theme ?? null,
      notif_prefs != null ? JSON.stringify(normalizeNotifPrefs(notif_prefs)) : null,
    ]
  );
  return result.rows[0] || null;
};

export const updateUserPassword = async (id, data) => {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const user = await client.query(
      `SELECT password_hash FROM users WHERE id=$1 FOR UPDATE`,
      [id]
    );
    if (!user.rows[0]) throw new Error("User not found");
    const valid = await bcrypt.compare(
      data.current_password,
      user.rows[0].password_hash
    );
    if (!valid) throw new Error("Current password is incorrect");
    const hash = await bcrypt.hash(
      data.new_password,
      Number(12)
    );
    const result = await client.query(
      `UPDATE users SET password_hash=$1,token_version=token_version+1,updated_at=NOW()
       WHERE id=$2
       RETURNING ${USER_FIELDS}`,
      [hash, id]
    );
    await client.query("COMMIT");
    await markTokenVersion(id, result.rows[0].token_version);
    return result.rows[0];
  } catch (e) {
    await client.query("ROLLBACK");
    throw e;
  } finally {
    client.release();
  }
};

export const uploadUserAvatar = async (id, avatar_url) => {
  const result = await pool.query(
    `UPDATE users SET avatar_url=$1,updated_at=NOW()
     WHERE id=$2
     RETURNING ${USER_FIELDS}`,
    [avatar_url, id]
  );
  return result.rows[0] || null;
};

export const updateUserSubscriptionStatus = async (id, subscription, unlockedExam = undefined) => {
  if (unlockedExam !== undefined) {
    const result = await pool.query(
      `UPDATE users SET subscription=$2, unlocked_exam=$3, updated_at=NOW()
       WHERE id=$1
       RETURNING ${USER_FIELDS}`,
      [id, subscription, unlockedExam]
    );
    return result.rows[0] || null;
  }
  const result = await pool.query(
    `UPDATE users SET subscription=$2,updated_at=NOW()
     WHERE id=$1
     RETURNING ${USER_FIELDS}`,
    [id, subscription]
  );
  return result.rows[0] || null;
};

export const updateUserPaymentUnlock = async (id, { subscription, unlocked_exam }) => {
  const result = await pool.query(
    `UPDATE users
     SET subscription = COALESCE($2, subscription),
         unlocked_exam = COALESCE($3, unlocked_exam),
         updated_at = NOW()
     WHERE id = $1
     RETURNING ${USER_FIELDS}`,
    [id, subscription, unlocked_exam]
  );
  return result.rows[0] || null;
};

export const createGoogleUser = async (data) => {
  const { email, full_name, avatar_url, subscription = "free", preference = null } = data;
  const result = await pool.query(
    `INSERT INTO users (email, full_name, avatar_url, auth_provider, subscription, is_email_verified, preference)
     VALUES ($1, $2, $3, 'google', $4, true, $5)
     RETURNING ${USER_FIELDS}`,
    [email, full_name, avatar_url, subscription, preference]
  );
  return result.rows[0];
};

export const getAdminStats = async () => {
  const result = await pool.query(
    `SELECT 
      COUNT(*) AS total_users,
      COUNT(*) FILTER (WHERE subscription='free') AS free_users,
      COUNT(*) FILTER (WHERE subscription='basic') AS basic_users,
      COUNT(*) FILTER (WHERE subscription='premium') AS premium_users,
      COUNT(*) FILTER (WHERE last_login_at >= NOW() - INTERVAL '7 days') AS active_users,
      COUNT(*) FILTER (WHERE unlocked_exam = 'IELTS') AS unlocked_ielts,
      COUNT(*) FILTER (WHERE unlocked_exam = 'PTE') AS unlocked_pte,
      COUNT(*) FILTER (WHERE unlocked_exam = 'BOTH') AS unlocked_both,
      COUNT(*) FILTER (WHERE unlocked_exam IS NULL) AS unlocked_none
     FROM users`
  );
  return result.rows[0];
};

// Deep analytics snapshot for Admin Analytics page
export const getAdminDeepAnalytics = async () => {
  const [users, tests, prep, posts, attempts, registrations] = await Promise.all([
    pool.query(
      `SELECT
         COUNT(*) AS total_users,
         COUNT(*) FILTER (WHERE subscription='free') AS free_users,
         COUNT(*) FILTER (WHERE subscription='basic') AS basic_users,
         COUNT(*) FILTER (WHERE subscription='premium') AS premium_users,
         COUNT(*) FILTER (WHERE last_login_at >= NOW() - INTERVAL '7 days') AS active_users,
         COUNT(*) FILTER (WHERE unlocked_exam = 'IELTS') AS unlocked_ielts,
         COUNT(*) FILTER (WHERE unlocked_exam = 'PTE') AS unlocked_pte,
         COUNT(*) FILTER (WHERE unlocked_exam = 'BOTH') AS unlocked_both,
         COUNT(*) FILTER (WHERE preference = 'IELTS') AS pref_ielts,
         COUNT(*) FILTER (WHERE preference = 'PTE') AS pref_pte
       FROM users`
    ),
    pool.query(
      `SELECT
         COUNT(*) AS total_mocks,
         COUNT(*) FILTER (WHERE is_published = true) AS published_mocks,
         COUNT(*) FILTER (WHERE is_published = false) AS draft_mocks,
         COUNT(*) FILTER (WHERE exam_type = 'IELTS') AS ielts_mocks,
         COUNT(*) FILTER (WHERE exam_type = 'PTE') AS pte_mocks
       FROM tests`
    ),
    pool.query(
      `SELECT
         COUNT(*) AS total_prep,
         COUNT(*) FILTER (WHERE LOWER(status) = 'published') AS published_prep,
         COUNT(*) FILTER (WHERE test_type = 'IELTS') AS ielts_prep,
         COUNT(*) FILTER (WHERE test_type = 'PTE') AS pte_prep
       FROM preparations`
    ),
    pool.query(
      `SELECT
         COUNT(*) FILTER (WHERE deleted_at IS NULL) AS total_posts,
         COUNT(*) FILTER (WHERE deleted_at IS NULL AND is_flagged = true) AS flagged_posts,
         COUNT(*) FILTER (WHERE deleted_at IS NOT NULL) AS deleted_posts
       FROM posts`
    ),
    pool.query(
      `SELECT
         COUNT(*) AS total_attempts,
         COUNT(*) FILTER (WHERE status = 'completed') AS completed_attempts,
         COUNT(*) FILTER (WHERE is_offline = true) AS offline_attempts,
         COALESCE(ROUND(AVG(overall_band_score) FILTER (WHERE status = 'completed'), 1), 0) AS avg_band
       FROM test_attempts`
    ),
    pool.query(
      `SELECT TO_CHAR(day, 'YYYY-MM-DD') AS day, count
       FROM (
         SELECT DATE(created_at) AS day, COUNT(*)::int AS count
         FROM users
         WHERE created_at >= NOW() - INTERVAL '14 days'
         GROUP BY DATE(created_at)
         ORDER BY day ASC
       ) t`
    ),
  ]);

  return {
    users: users.rows[0],
    mocks: tests.rows[0],
    prep: prep.rows[0],
    community: posts.rows[0],
    attempts: attempts.rows[0],
    registrations_14d: registrations.rows,
  };
};

// Global TopBar search across users / mocks / prep / posts
export const adminGlobalSearch = async (q, limit = 5) => {
  const like = `%${q}%`;
  const [users, mocks, prep, posts] = await Promise.all([
    pool.query(
      `SELECT id, full_name AS label, email AS sub
       FROM users
       WHERE full_name ILIKE $1 OR email ILIKE $1
       ORDER BY created_at DESC
       LIMIT $2`,
      [like, limit]
    ),
    pool.query(
      `SELECT id, title AS label, exam_type::text AS sub
       FROM tests
       WHERE title ILIKE $1
       ORDER BY updated_at DESC
       LIMIT $2`,
      [like, limit]
    ),
    pool.query(
      `SELECT id, title AS label, section::text AS sub
       FROM preparations
       WHERE title ILIKE $1 OR COALESCE(summary, '') ILIKE $1
       ORDER BY updated_at DESC
       LIMIT $2`,
      [like, limit]
    ),
    pool.query(
      `SELECT id, title AS label, topic_tag::text AS sub
       FROM posts
       WHERE deleted_at IS NULL AND (title ILIKE $1 OR content ILIKE $1)
       ORDER BY created_at DESC
       LIMIT $2`,
      [like, limit]
    ),
  ]);

  return {
    users: users.rows.map((r) => ({ ...r, type: "user", path: "/users" })),
    mocks: mocks.rows.map((r) => ({ ...r, type: "mock", path: "/mocks" })),
    prep: prep.rows.map((r) => ({ ...r, type: "prep", path: "/preparation" })),
    posts: posts.rows.map((r) => ({ ...r, type: "post", path: "/community" })),
  };
};

export const fetchAllUsers = async (limit, offset, search = "", subscription = "", preference = "") => {
  let query = `
    SELECT 
      'USR-' || LPAD(ROW_NUMBER() OVER(ORDER BY created_at ASC)::text, 3, '0') AS dynamic_id,
      id, full_name, email, role, subscription, preference, unlocked_exam, last_login_at, created_at 
    FROM users 
    WHERE 1=1
  `;
  const params = [];
  let paramIndex = 1;
  if (search) {
    query += ` AND (full_name ILIKE $${paramIndex} OR email ILIKE $${paramIndex})`;
    params.push(`%${search}%`);
    paramIndex++;
  }
  if (subscription && subscription.toLowerCase() !== "all") {
    query += ` AND subscription = $${paramIndex}`;
    params.push(subscription.toLowerCase());
    paramIndex++;
  }
  if (preference && preference.toLowerCase() !== "all") {
    query += ` AND preference = $${paramIndex}`;
    params.push(preference.toUpperCase());
    paramIndex++;
  }
  let mainQuery = `SELECT * FROM (${query}) AS sub_query ORDER BY created_at DESC LIMIT $${paramIndex} OFFSET $${paramIndex + 1}`;
  params.push(limit, offset);
  const result = await pool.query(mainQuery, params);
  return result.rows;
};

export const incrementTokenVersion = async (id) => {
  const result = await pool.query(
    `UPDATE users SET token_version=token_version+1,updated_at=NOW()
     WHERE id=$1 RETURNING token_version`,
    [id]
  );
  if (result.rows[0]) await markTokenVersion(id, result.rows[0].token_version);
  return result.rows[0] || null;
};

export const saveRefreshToken = async (userId, token, expiresAt) => {
  await pool.query(
    `INSERT INTO refresh_tokens (user_id,token,expires_at)
     VALUES ($1,$2,$3)`,
    [userId, token, expiresAt]
  );
};

export const findRefreshToken = async (token) => {
  const result = await pool.query(
    `SELECT *, (expires_at < NOW()) as is_expired FROM refresh_tokens WHERE token=$1`,
    [token]
  );
  return result.rows[0] || null;
};

export const deleteRefreshToken = async (token) => {
  await pool.query(
    `DELETE FROM refresh_tokens WHERE token=$1`,
    [token]
  );
};

export const deleteAllUserTokens = async (userId) => {
  await pool.query(
    `DELETE FROM refresh_tokens WHERE user_id=$1`,
    [userId]
  );
};

export const updateUserFcmToken = async (id, fcm_token) => {
  const result = await pool.query(
    `UPDATE users SET fcm_token=$1, updated_at=NOW()
     WHERE id=$2
     RETURNING id, fcm_token, updated_at`,
    [fcm_token, id]
  );
  if (result.rowCount === 0) throw new Error("User not found");
  return result.rows[0];
};

export const getUserHistoricalResults = async (userId) => {
  const result = await pool.query(
    `SELECT ta.id AS attempt_id, ta.test_id, t.title AS test_title, t.exam_type,
            ta.overall_band_score, ta.reading_score, ta.listening_score, 
            ta.writing_score, ta.speaking_score, ta.feedback, ta.status,
            ta.sync_status, ta.is_offline,
            ta.created_at, ta.client_started_at, ta.client_completed_at,
            af.task_response_score, af.coherence_cohesion_score, 
            af.lexical_resource_score, af.grammatical_range_score,
            af.detailed_analysis, af.improvement_suggestions
     FROM test_attempts ta
     JOIN tests t ON ta.test_id = t.id
     LEFT JOIN ai_feedback af ON ta.id = af.attempt_id
     WHERE ta.user_id = $1::uuid
     ORDER BY ta.created_at DESC`,
    [userId]
  );
  return result.rows;
};

export const createAppFeedback = async ({ userId, rating, category, comment }) => {
  const result = await pool.query(
    `INSERT INTO user_app_feedback (user_id, rating, category, comment)
     VALUES ($1, $2, $3, $4)
     RETURNING id, user_id, rating, category, comment, created_at`,
    [userId, rating, category, comment],
  );
  return result.rows[0];
};
