// Applies src/database/migrations/011_community_user_controls.sql (additive, safe to re-run).
// Usage (from Backend/):  node scripts/run_009_community_pin.js
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import pool from "../src/config/db.js";

const here = path.dirname(fileURLToPath(import.meta.url));
const sqlPath = path.join(here, "../src/database/migrations/011_community_user_controls.sql");

try {
  await pool.query(fs.readFileSync(sqlPath, "utf8"));
  const { rows } = await pool.query(
    `SELECT to_regclass('public.post_hides') AS hides, to_regclass('public.user_blocks') AS blocks,
            to_regclass('public.post_mutes') AS mutes, to_regclass('public.post_reports') AS reports`,
  );
  console.log("OK: 011 applied.", rows[0]);
} catch (e) {
  console.error("Migration failed:", e.message);
  process.exitCode = 1;
} finally {
  await pool.end();
}
