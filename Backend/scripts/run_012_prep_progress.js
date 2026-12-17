// Applies src/database/migrations/012_prep_progress.sql (additive, safe to re-run).
// Usage (from Backend/):  node scripts/run_012_prep_progress.js
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import pool from "../src/config/db.js";

const here = path.dirname(fileURLToPath(import.meta.url));
const sqlPath = path.join(here, "../src/database/migrations/012_prep_progress.sql");

try {
  await pool.query(fs.readFileSync(sqlPath, "utf8"));
  const { rows } = await pool.query(
    `SELECT to_regclass('public.lesson_progress') AS progress, to_regclass('public.prep_section_visits') AS visits`,
  );
  console.log("OK: 012 applied.", rows[0]);
} catch (e) {
  console.error("Migration failed:", e.message);
  process.exitCode = 1;
} finally {
  await pool.end();
}
