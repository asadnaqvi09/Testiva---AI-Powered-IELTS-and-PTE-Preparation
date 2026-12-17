import pool from "../../../../config/db.js";

export const getProgress = async ({ userId, exam }) => {
    const completed = await pool.query(
        `SELECT section, lesson_key
         FROM lesson_progress
         WHERE user_id = $1 AND exam = $2`,
        [userId, exam]
    );
    const visits = await pool.query(
        `SELECT section, visited_at
         FROM prep_section_visits
         WHERE user_id = $1 AND exam = $2
         ORDER BY visited_at DESC`,
        [userId, exam]
    );
    return { completed: completed.rows, visits: visits.rows };
};

export const setLessonCompleted = async ({ userId, exam, section, lessonKey, completed }) => {
    if (completed) {
        await pool.query(
            `INSERT INTO lesson_progress (user_id, exam, section, lesson_key)
             VALUES ($1, $2, $3, $4)
             ON CONFLICT (user_id, exam, section, lesson_key) DO NOTHING`,
            [userId, exam, section, lessonKey]
        );
    } else {
        await pool.query(
            `DELETE FROM lesson_progress
             WHERE user_id = $1 AND exam = $2 AND section = $3 AND lesson_key = $4`,
            [userId, exam, section, lessonKey]
        );
    }
};

export const recordVisit = async ({ userId, exam, section }) => {
    await pool.query(
        `INSERT INTO prep_section_visits (user_id, exam, section, visited_at)
         VALUES ($1, $2, $3, NOW())
         ON CONFLICT (user_id, exam, section) DO UPDATE SET visited_at = NOW()`,
        [userId, exam, section]
    );
};

export const getBookmarks = async ({ userId, exam }) => {
    const result = await pool.query(
        `SELECT section, lesson_key
         FROM lesson_bookmarks
         WHERE user_id = $1 AND exam = $2`,
        [userId, exam]
    );
    return result.rows;
};

export const setBookmark = async ({ userId, exam, section, lessonKey, saved }) => {
    if (saved) {
        await pool.query(
            `INSERT INTO lesson_bookmarks (user_id, exam, section, lesson_key)
             VALUES ($1, $2, $3, $4)
             ON CONFLICT (user_id, exam, section, lesson_key) DO NOTHING`,
            [userId, exam, section, lessonKey]
        );
    } else {
        await pool.query(
            `DELETE FROM lesson_bookmarks
             WHERE user_id = $1 AND exam = $2 AND section = $3 AND lesson_key = $4`,
            [userId, exam, section, lessonKey]
        );
    }
};
