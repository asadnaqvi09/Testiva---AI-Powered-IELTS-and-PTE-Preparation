/**
 * Mint a short-lived admin access token for Playwright / local smoke.
 * Prints a single JSON line: { accessToken, user }
 */
import pkg from "pg";
import jwt from "jsonwebtoken";
import "./../src/config/env.js";

const { Pool } = pkg;
const pool = new Pool({
  host: process.env.DB_HOST,
  port: process.env.DB_PORT,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  ssl: { rejectUnauthorized: false },
});

try {
  const { rows } = await pool.query(
    `SELECT id, email, full_name, role, subscription, preference, token_version, unlocked_exam
     FROM users WHERE role = 'admin' ORDER BY created_at ASC LIMIT 1`,
  );
  if (!rows[0]) {
    console.error("No admin user in DB");
    process.exit(1);
  }
  const user = rows[0];
  const accessToken = jwt.sign(
    {
      id: user.id,
      role: user.role,
      subscription: user.subscription || "premium",
      tokenVersion: user.token_version ?? 0,
      preference: user.preference,
      unlocked_exam: user.unlocked_exam ?? null,
    },
    process.env.JWT_SECRET,
    { expiresIn: process.env.JWT_EXPIRES_IN || "15m" },
  );
  process.stdout.write(
    `${JSON.stringify({
      accessToken,
      user: {
        id: user.id,
        name: user.full_name || "Admin",
        email: user.email,
        role: "admin",
        subscription: user.subscription || "premium",
        preference: user.preference || "IELTS",
        theme: "light",
      },
    })}\n`,
  );
} finally {
  await pool.end().catch(() => {});
}
