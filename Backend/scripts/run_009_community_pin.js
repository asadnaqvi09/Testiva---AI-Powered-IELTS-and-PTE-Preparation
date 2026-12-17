// Applies src/database/migrations/009_community_pin.sql (additive, safe to re-run).
// Usage (from Backend/):  node scripts/run_009_community_pin.js
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import pool from "../src/config/db.js";

const here = path.dirname(fileURLToPath(import.meta.url));
const sqlPath = path.join(here, "../src/database/migrations/009_community_pin.sql");

try {
  await pool.query(fs.readFileSync(sqlPath, "utf8"));
  const { rows } = await pool.query(
    `SELECT column_name FROM information_schema.columns
     WHERE table_name = 'posts' AND column_name = 'pinned_at'`,
  );
  console.log(rows.length ? "OK: 009 applied (posts.pinned_at exists)." : "009 ran but pinned_at not found.");
} catch (e) {
  console.error("Migration failed:", e.message);
  process.exitCode = 1;
} finally {
  await pool.end();
}
