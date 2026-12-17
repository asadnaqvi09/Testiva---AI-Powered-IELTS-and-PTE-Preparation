// Applies src/database/migrations/013_lesson_bookmarks.sql (additive, safe to re-run).
// Usage (from Backend/):  node scripts/run_013_lesson_bookmarks.js
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import pool from "../src/config/db.js";

const here = path.dirname(fileURLToPath(import.meta.url));
const sqlPath = path.join(here, "../src/database/migrations/013_lesson_bookmarks.sql");

try {
  await pool.query(fs.readFileSync(sqlPath, "utf8"));
  const { rows } = await pool.query(
    `SELECT to_regclass('public.lesson_bookmarks') AS bookmarks`,
  );
  console.log("OK: 013 applied.", rows[0]);
} catch (e) {
  console.error("Migration failed:", e.message);
  process.exitCode = 1;
} finally {
  await pool.end();
}
