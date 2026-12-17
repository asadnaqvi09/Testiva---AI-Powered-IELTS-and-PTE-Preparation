// Applies src/database/migrations/008_safepay_payments.sql (additive, safe to re-run).
// Usage (from Backend/):  node scripts/run_008_safepay.js
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import pool from "../src/config/db.js";

const here = path.dirname(fileURLToPath(import.meta.url));
const sqlPath = path.join(here, "../src/database/migrations/008_safepay_payments.sql");

try {
  await pool.query(fs.readFileSync(sqlPath, "utf8"));
  const { rows } = await pool.query(
    `SELECT to_regclass('public.payment_checkouts') AS checkouts,
            to_regclass('public.payment_webhook_events') AS webhooks`,
  );
  console.log("OK: 008 applied.", rows[0]);
} catch (e) {
  console.error("Migration failed:", e.message);
  process.exitCode = 1;
} finally {
  await pool.end();
}
