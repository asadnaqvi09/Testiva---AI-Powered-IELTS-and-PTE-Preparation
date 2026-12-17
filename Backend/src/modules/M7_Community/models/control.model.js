import pool from '../../../config/db.js';

export const hidePost = async ({ userId, postId }) => {
  await pool.query(
    `INSERT INTO post_hides (user_id, post_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
    [userId, postId]
  );
};

export const unhidePost = async ({ userId, postId }) => {
  await pool.query(`DELETE FROM post_hides WHERE user_id = $1 AND post_id = $2`, [userId, postId]);
};

export const mutePost = async ({ userId, postId }) => {
  await pool.query(
    `INSERT INTO post_mutes (user_id, post_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
    [userId, postId]
  );
};

export const unmutePost = async ({ userId, postId }) => {
  await pool.query(`DELETE FROM post_mutes WHERE user_id = $1 AND post_id = $2`, [userId, postId]);
};

export const getUserBasic = async (userId) => {
  const result = await pool.query(
    `SELECT id, full_name, avatar_url, role FROM users WHERE id = $1`,
    [userId]
  );
  return result.rows[0] || null;
};

export const blockUser = async ({ blockerId, blockedId }) => {
  await pool.query(
    `INSERT INTO user_blocks (blocker_id, blocked_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`,
    [blockerId, blockedId]
  );
};

export const unblockUser = async ({ blockerId, blockedId }) => {
  await pool.query(
    `DELETE FROM user_blocks WHERE blocker_id = $1 AND blocked_id = $2`,
    [blockerId, blockedId]
  );
};

export const listBlockedUsers = async (blockerId) => {
  const result = await pool.query(
    `SELECT u.id, u.full_name, u.avatar_url
     FROM user_blocks ub
     JOIN users u ON u.id = ub.blocked_id
     WHERE ub.blocker_id = $1
     ORDER BY ub.created_at DESC`,
    [blockerId]
  );
  return result.rows;
};

// Returns true when the report is new, false when this user already reported the post.
export const createReport = async ({ postId, reporterId, reason }) => {
  const result = await pool.query(
    `INSERT INTO post_reports (post_id, reporter_id, reason)
     VALUES ($1, $2, $3)
     ON CONFLICT DO NOTHING
     RETURNING post_id`,
    [postId, reporterId, reason || null]
  );
  return result.rows.length > 0;
};

export const countReports = async (postId) => {
  const result = await pool.query(
    `SELECT COUNT(*)::INT AS total FROM post_reports WHERE post_id = $1`,
    [postId]
  );
  return result.rows[0]?.total || 0;
};

// True when a notification between these two people about this post must not be delivered:
// the recipient muted the post, or either side blocked the other.
export const isNotificationSuppressed = async ({ recipientId, actorId, postId }) => {
  const result = await pool.query(
    `SELECT (
        EXISTS (SELECT 1 FROM post_mutes WHERE user_id = $1 AND post_id = $3)
        OR EXISTS (
          SELECT 1 FROM user_blocks
          WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1)
        )
     ) AS suppressed`,
    [recipientId, actorId, postId]
  );
  return Boolean(result.rows[0]?.suppressed);
};
