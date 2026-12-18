import pool from '../../../config/db.js';

export const createPost = async ({
  userId,
  topicTag,
  title,
  content,
  imageUrl = null,
  isFlagged = false,
  flaggedBy = null,
  flagReason = null,
}) => {
  const result = await pool.query(
    `INSERT INTO posts (user_id, topic_tag, title, content, image_url, is_flagged, flagged_by, flag_reason)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
     RETURNING id, user_id, topic_tag, title, content, image_url, is_flagged, flagged_by, flag_reason, created_at`,
    [userId, topicTag, title, content, imageUrl || null, Boolean(isFlagged), flaggedBy, flagReason]
  );
  return result.rows[0];
};

// Anti-spam helpers used by createPost in the controller.
export const countRecentPostsByUser = async ({ userId, seconds }) => {
  const result = await pool.query(
    `SELECT COUNT(*)::INT AS total
     FROM posts
     WHERE user_id = $1
       AND created_at > NOW() - ($2::int * INTERVAL '1 second')`,
    [userId, seconds]
  );
  return result.rows[0]?.total || 0;
};

export const hasDuplicatePost = async ({ userId, title, content, minutes }) => {
  const result = await pool.query(
    `SELECT 1
     FROM posts
     WHERE user_id = $1
       AND deleted_at IS NULL
       AND created_at > NOW() - ($4::int * INTERVAL '1 minute')
       AND LOWER(TRIM(title)) = LOWER(TRIM($2))
       AND LOWER(TRIM(content)) = LOWER(TRIM($3))
     LIMIT 1`,
    [userId, title, content, minutes]
  );
  return result.rows.length > 0;
};

export const getPostById = async (postId) => {
  const result = await pool.query(
    `SELECT 
        p.id,
        p.user_id,
        p.topic_tag,
        p.title,
        p.content,
        p.image_url,
        p.is_flagged,
        p.flagged_by,
        p.flag_reason,
        p.pinned_at,
        p.edited_at,
        p.created_at,
        p.updated_at,
        u.full_name,
        u.avatar_url,
        u.subscription AS subscription_type,
        COUNT(DISTINCT pl.user_id)::INT AS like_count,
        COUNT(DISTINCT c.id)::INT AS comment_count,
        COUNT(DISTINCT ps.id)::INT AS share_count
     FROM posts p
     JOIN users u 
        ON u.id = p.user_id
     LEFT JOIN post_likes pl
        ON pl.post_id = p.id
     LEFT JOIN comments c
        ON c.post_id = p.id
        AND c.deleted_at IS NULL
        AND c.is_flagged = FALSE
     LEFT JOIN post_shares ps
        ON ps.post_id = p.id
     WHERE p.id = $1
     AND p.deleted_at IS NULL
     GROUP BY 
        p.id,
        u.full_name,
        u.avatar_url,
        u.subscription`,
    [postId]
  );
  return result.rows[0] || null;
};

export const getPostWithUserEmail = async (postId) => {
  const result = await pool.query(
    `SELECT p.id, p.title, p.user_id,
            u.full_name, u.email
     FROM posts p
     JOIN users u ON u.id = p.user_id
     WHERE p.id = $1 AND p.deleted_at IS NULL`,
    [postId]
  );
  return result.rows[0] || null;
};

export const getPostsPaginated = async ({ topicTag, filter, search, limit, offset, userId, applyViewerFilters = false }) => {
  const conditions = ['p.deleted_at IS NULL'];
  const params = [];
  let i = 1;
  // Student feed only: skip posts the viewer hid and posts of people blocked in either direction.
  if (applyViewerFilters && userId) {
    params.push(userId);
    const viewerIdx = i++;
    conditions.push(`NOT EXISTS (SELECT 1 FROM post_hides ph WHERE ph.post_id = p.id AND ph.user_id = $${viewerIdx})`);
    conditions.push(`NOT EXISTS (
      SELECT 1 FROM user_blocks ub
      WHERE (ub.blocker_id = $${viewerIdx} AND ub.blocked_id = p.user_id)
         OR (ub.blocker_id = p.user_id AND ub.blocked_id = $${viewerIdx})
    )`);
  }
  if (topicTag && topicTag !== 'ALL') {
    conditions.push(`p.topic_tag = $${i++}`);
    params.push(topicTag);
  }
  if (filter === 'flagged') {
    conditions.push('p.is_flagged = TRUE');
  } else if (filter === 'clean') {
    conditions.push('p.is_flagged = FALSE');
  }
  if (search) {
    // Student feed (applyViewerFilters) must not expose or match other users' emails.
    const emailMatch = applyViewerFilters ? '' : ` OR u.email ILIKE $${i}`;
    conditions.push(`(u.full_name ILIKE $${i}${emailMatch} OR p.topic_tag::TEXT ILIKE $${i})`);
    params.push(`%${search}%`);
    i++;
  }
  const where = conditions.join(' AND ');
  const likedIdx = i;       
  const limitIdx = i + 1;   
  const offsetIdx = i + 2;  
  const dataParams = [...params, userId, limit, offset];
  const countParams = [...params];
  const [rows, countRow] = await Promise.all([
    pool.query(
      `SELECT p.id, p.user_id, p.topic_tag, p.title, p.content, p.image_url,
              p.is_flagged, p.flagged_by, p.flag_reason, p.pinned_at, p.edited_at,
              p.created_at, p.updated_at,
              u.full_name, u.avatar_url, ${applyViewerFilters ? 'NULL::text' : 'u.email'} AS email,
              COUNT(DISTINCT pl.user_id)::INT AS like_count,
              COUNT(DISTINCT c.id)::INT        AS comment_count,
              COUNT(DISTINCT ps.id)::INT       AS share_count,
              EXISTS(
                SELECT 1 FROM post_likes pl2
                WHERE pl2.post_id = p.id AND pl2.user_id = $${likedIdx}
              ) AS liked_by_me,
              EXISTS(
                SELECT 1 FROM post_mutes pm
                WHERE pm.post_id = p.id AND pm.user_id = $${likedIdx}
              ) AS muted_by_me
       FROM posts p
       JOIN users u ON u.id = p.user_id
       LEFT JOIN post_likes pl   ON pl.post_id = p.id
       LEFT JOIN comments c      ON c.post_id = p.id AND c.deleted_at IS NULL AND c.is_flagged = FALSE
       LEFT JOIN post_shares ps  ON ps.post_id = p.id
       WHERE ${where}
       GROUP BY p.id, u.full_name, u.avatar_url, u.email -- FIXED: u.email added here to satisfy Postgres rules
       ORDER BY p.pinned_at DESC NULLS LAST, p.created_at DESC
       LIMIT $${limitIdx} OFFSET $${offsetIdx}`,
      dataParams
    ),
    pool.query(
      `SELECT COUNT(DISTINCT p.id)::INT AS total
       FROM posts p
       JOIN users u ON u.id = p.user_id
       WHERE ${where}`,
      countParams
    ),
  ]);
  return { posts: rows.rows, total: countRow.rows[0]?.total || 0 };
};

export const updatePost = async ({
  postId,
  userId,
  title,
  content,
  isFlagged,
  flaggedBy,
  flagReason,
}) => {
  const result = await pool.query(
    `UPDATE posts
     SET title = COALESCE($1, title),
         content = COALESCE($2, content),
         is_flagged = COALESCE($5, is_flagged),
         flagged_by = CASE
           WHEN $5 IS TRUE THEN $6::flag_source
           WHEN $5 IS FALSE THEN NULL
           ELSE flagged_by
         END,
         flag_reason = CASE
           WHEN $5 IS TRUE THEN $7
           WHEN $5 IS FALSE THEN NULL
           ELSE flag_reason
         END,
         edited_at = CASE
           WHEN ($1 IS NOT NULL AND $1 IS DISTINCT FROM title)
             OR ($2 IS NOT NULL AND $2 IS DISTINCT FROM content) THEN NOW()
           ELSE edited_at
         END,
         updated_at = NOW()
     WHERE id = $3 AND user_id = $4 AND deleted_at IS NULL
     RETURNING id, title, content, is_flagged, flagged_by, flag_reason, updated_at`,
    [
      title,
      content,
      postId,
      userId,
      typeof isFlagged === "boolean" ? isFlagged : null,
      flaggedBy ?? null,
      flagReason ?? null,
    ]
  );
  return result.rows[0] || null;
};

export const softDeletePost = async ({ postId, userId }) => {
  const result = await pool.query(
    `UPDATE posts SET deleted_at = NOW()
     WHERE id = $1 AND user_id = $2 AND deleted_at IS NULL
     RETURNING id`,
    [postId, userId]
  );
  return result.rows[0] || null;
};

export const adminDeletePost = async (postId) => {
  const result = await pool.query(
    `UPDATE posts SET deleted_at = NOW()
     WHERE id = $1 AND deleted_at IS NULL
     RETURNING id`,
    [postId]
  );
  return result.rows[0] || null;
};

export const flagPost = async ({ postId, flaggedBy, flagReason }) => {
  const result = await pool.query(
    `UPDATE posts
     SET is_flagged = TRUE, flagged_by = $1, flag_reason = $2, updated_at = NOW()
     WHERE id = $3 AND deleted_at IS NULL
     RETURNING id, is_flagged, flagged_by, flag_reason`,
    [flaggedBy, flagReason, postId]
  );
  return result.rows[0] || null;
};

export const unflagPost = async (postId) => {
  const result = await pool.query(
    `UPDATE posts
     SET is_flagged = FALSE, flagged_by = NULL, flag_reason = NULL, updated_at = NOW()
     WHERE id = $1 AND deleted_at IS NULL
     RETURNING id`,
    [postId]
  );
  return result.rows[0] || null;
};

export const getAdminPostStats = async ({ search, filter, topicTag }) => {
  const conditions = ['p.deleted_at IS NULL'];
  const params = [];
  let i = 1;
  if (topicTag && topicTag !== 'ALL') {
    conditions.push(`p.topic_tag = $${i++}`);
    params.push(topicTag);
  }
  if (filter === 'flagged') {
    conditions.push('p.is_flagged = TRUE');
  } else if (filter === 'clean') {
    conditions.push('p.is_flagged = FALSE');
  }
  if (search) {
    conditions.push(`(u.full_name ILIKE $${i} OR u.email ILIKE $${i} OR p.topic_tag::TEXT ILIKE $${i})`);
    params.push(`%${search}%`);
    i++;
  }
  const whereClause = conditions.join(' AND ');
  const result = await pool.query(
    `SELECT
       COUNT(DISTINCT p.id)::INT AS total_posts,
       COUNT(DISTINCT p.id) FILTER (WHERE p.is_flagged = TRUE)::INT AS flagged_posts,
       COUNT(DISTINCT p.id) FILTER (WHERE p.is_flagged = FALSE)::INT AS clean_posts, -- ADDED: Clean posts counter
       COUNT(DISTINCT p.id) FILTER (WHERE p.created_at >= CURRENT_DATE)::INT AS today_posts
     FROM posts p
     JOIN users u ON u.id = p.user_id
     WHERE ${whereClause}`,
    params
  );
  return result.rows[0] || { total_posts: 0, flagged_posts: 0, clean_posts: 0, today_posts: 0 };
};

export const countPinnedPosts = async () => {
  const result = await pool.query(
    `SELECT COUNT(*)::INT AS total FROM posts WHERE pinned_at IS NOT NULL AND deleted_at IS NULL`
  );
  return result.rows[0]?.total || 0;
};

export const pinPost = async (postId) => {
  const result = await pool.query(
    `UPDATE posts SET pinned_at = COALESCE(pinned_at, NOW())
     WHERE id = $1 AND deleted_at IS NULL
     RETURNING id, pinned_at`,
    [postId]
  );
  return result.rows[0] || null;
};

export const unpinPost = async (postId) => {
  const result = await pool.query(
    `UPDATE posts SET pinned_at = NULL
     WHERE id = $1 AND deleted_at IS NULL
     RETURNING id, pinned_at`,
    [postId]
  );
  return result.rows[0] || null;
};
