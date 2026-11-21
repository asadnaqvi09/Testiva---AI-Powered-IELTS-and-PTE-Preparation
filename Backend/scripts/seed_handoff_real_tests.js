/**
 * Replace ALL DB tests with docs/handoff-real-tests packs.
 * Uploads local audio/images to Cloudinary, then inserts 6 published mocks.
 *
 * Usage (from Backend/):
 *   npm run seed:handoff-real-tests
 *   SEED_PUBLISH=false npm run seed:handoff-real-tests
 *   SEED_SKIP_UPLOAD=true npm run seed:handoff-real-tests   # reuse prior URL map if present
 */
import fs from "fs";
import path from "path";
import { fileURLToPath, pathToFileURL } from "url";
import pool from "../src/config/db.js";
import cloudinary from "../src/config/cloudinary.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const HANDOFF_ROOT = path.resolve(__dirname, "../../docs/handoff-real-tests");
const URL_CACHE_PATH = path.join(HANDOFF_ROOT, ".uploaded_urls.json");
const PUBLISH = String(process.env.SEED_PUBLISH ?? "true").toLowerCase() !== "false";
const SKIP_UPLOAD = String(process.env.SEED_SKIP_UPLOAD ?? "false").toLowerCase() === "true";

const typeMapUrl = pathToFileURL(
  path.resolve(__dirname, "../../docs/mock-content/_seed/typeMap.js"),
).href;
const { TYPE_MAP } = await import(typeMapUrl);

const TYPE_ALIASES = {
  "Part 1 Interview": "Part 1: Interview",
  "Part 2 Cue Card": "Part 2: Cue Card",
  "Part 3 Discussion": "Part 3: Discussion",
  "Writing Opinion": "Opinion",
};

const DISPLAY_IDS = {
  listening: "pack_il",
  reading: "pack_ir",
  writing: "pack_iw",
  speaking: "pack_is",
  ielts_full: "pack_if",
  pte_full: "pack_pf",
};

function readJson(filePath) {
  return JSON.parse(fs.readFileSync(filePath, "utf8"));
}

function cleanMediaRef(ref) {
  if (!ref || typeof ref !== "string") return null;
  return ref.replace(/\s*\(optional\)\s*$/i, "").trim() || null;
}

function resolveLocalMedia(baseDir, rel) {
  const cleaned = cleanMediaRef(rel);
  if (!cleaned) return null;
  const direct = path.join(baseDir, cleaned);
  if (fs.existsSync(direct)) return direct;

  const basename = path.basename(cleaned);
  const searchRoots = [
    baseDir,
    path.join(baseDir, "speaking_prompt_audio"),
    path.join(baseDir, "listening_clips"),
    path.join(baseDir, "examiner_audio_optional"),
  ];
  for (const root of searchRoots) {
    const candidate = path.join(root, basename);
    if (fs.existsSync(candidate)) return candidate;
    const nested = path.join(root, cleaned);
    if (fs.existsSync(nested)) return nested;
  }
  return null;
}

function mapUiType(rawType) {
  const ui = TYPE_ALIASES[rawType] || rawType;
  const mapped = TYPE_MAP[ui];
  if (!mapped) throw new Error(`Unknown question type: ${rawType}`);
  return { ui_type: ui, ...mapped };
}

function normalizeCorrectAnswer(q) {
  if (q.type === "Matching") {
    return Array.isArray(q.pairs) ? q.pairs : [];
  }
  if (q.type === "Multi-select") {
    return Array.isArray(q.correct_answer) ? q.correct_answer : [];
  }
  if (q.correct_answer == null || q.correct_answer === "") return {};
  return q.correct_answer;
}

function isWritingUi(uiType) {
  return [
    "Chart Description",
    "Opinion",
    "Discussion",
    "Problem & Solution",
    "Advantages & Disadvantages",
    "Two-Part Question",
  ].includes(uiType);
}

function isSpeakingUi(uiType) {
  return uiType.startsWith("Part ");
}

function inferSectionType(title) {
  const t = String(title || "").toLowerCase();
  if (t.includes("speaking") && t.includes("writing")) return "speaking_writing";
  if (t.includes("listening")) return "listening";
  if (t.includes("reading")) return "reading";
  if (t.includes("speaking")) return "speaking";
  if (t.includes("writing")) return "writing";
  throw new Error(`Cannot infer section_type from title: ${title}`);
}

async function uploadLocalFile(absPath, urlMap) {
  const relKey = path.relative(HANDOFF_ROOT, absPath).replace(/\\/g, "/");
  if (urlMap[relKey]) return urlMap[relKey];

  const ext = path.extname(absPath).toLowerCase();
  const isAudio = [".mp3", ".wav", ".m4a", ".ogg"].includes(ext);
  console.log(`  ↑ Cloudinary: ${relKey}`);
  const result = await cloudinary.uploader.upload(absPath, {
    folder: "testiva/tests",
    resource_type: isAudio ? "video" : "image",
    use_filename: true,
    unique_filename: true,
  });
  urlMap[relKey] = result.secure_url;
  return result.secure_url;
}

function collectMediaPaths() {
  const files = [];
  const walk = (dir) => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (/\.(mp3|wav|m4a|png|jpe?g|webp)$/i.test(entry.name)) files.push(full);
    }
  };
  walk(HANDOFF_ROOT);
  return files;
}

async function ensureAssetsUploaded() {
  let urlMap = {};
  if (fs.existsSync(URL_CACHE_PATH)) {
    try {
      urlMap = JSON.parse(fs.readFileSync(URL_CACHE_PATH, "utf8"));
    } catch {
      urlMap = {};
    }
  }

  if (SKIP_UPLOAD) {
    console.log("SEED_SKIP_UPLOAD=true — using cached URLs only.");
    return urlMap;
  }

  const media = collectMediaPaths();
  console.log(`Uploading ${media.length} media files to Cloudinary…`);
  for (const abs of media) {
    await uploadLocalFile(abs, urlMap);
  }
  fs.writeFileSync(URL_CACHE_PATH, JSON.stringify(urlMap, null, 2));
  console.log(`Cached ${Object.keys(urlMap).length} URLs → ${path.relative(process.cwd(), URL_CACHE_PATH)}`);
  return urlMap;
}

function mediaUrl(urlMap, baseDir, rel) {
  const abs = resolveLocalMedia(baseDir, rel);
  if (!abs) return null;
  const key = path.relative(HANDOFF_ROOT, abs).replace(/\\/g, "/");
  return urlMap[key] || null;
}

function mapQuestion(q, ctx) {
  const mapped = mapUiType(q.type);
  const uiType = mapped.ui_type;
  const content = {};
  if (q.notes) content.notes = q.notes;
  if (q.pte_task_label) content.pte_task_label = q.pte_task_label;
  if (uiType === "Part 2: Cue Card") content.cue_card = q.question_text;

  let audioUrl = null;
  if (q.audio_file) {
    audioUrl = mediaUrl(ctx.urlMap, ctx.baseDir, q.audio_file);
  } else if (ctx.sectionAudioUrl && ["listening"].includes(ctx.sectionType)) {
    audioUrl = ctx.sectionAudioUrl;
  }

  let imageUrl = null;
  if (q.image_file) {
    imageUrl = mediaUrl(ctx.urlMap, ctx.baseDir, q.image_file);
  } else if (ctx.sectionImageUrl && (uiType === "Chart Description" || uiType === "Part 2: Cue Card")) {
    imageUrl = ctx.sectionImageUrl;
  }

  const maxWords = q.max_words ?? q.word_limit ?? 0;
  const minWords = q.min_words ?? 0;
  let wordLimitInstruction = null;
  if (isWritingUi(uiType) && minWords) {
    wordLimitInstruction = `Write at least ${minWords} words.`;
  } else if (maxWords && ["Form Fill", "Short Answer", "Sentence Completion"].includes(uiType)) {
    wordLimitInstruction = `NO MORE THAN ${maxWords} WORD${maxWords === 1 ? "" : "S"}.`;
  }

  return {
    question_type: mapped.question_type,
    sub_question_type: mapped.sub_question_type,
    passage_text: ctx.passageText ?? null,
    question_text: q.question_text || "(No question text)",
    word_limit_instruction: wordLimitInstruction,
    options: Array.isArray(q.options) ? q.options : [],
    correct_answer: normalizeCorrectAnswer(q),
    content,
    audio_url: audioUrl,
    image_url: imageUrl,
    marks: 1,
    difficulty: ctx.difficulty || "medium",
    min_words: minWords,
    max_words: maxWords || 0,
    prep_time_seconds: q.prep_seconds ?? 0,
    record_time_seconds: q.recording_limit_seconds ?? 0,
    tags: q.pte_task_label ? [q.pte_task_label] : [],
    ui_type: uiType,
  };
}

function mapSection(sec, ctx, orderNumber) {
  const sectionType = inferSectionType(sec.title);
  if (sectionType === "speaking_writing") {
    throw new Error("Use splitSpeakingWriting() for PTE Speaking & Writing");
  }

  const sectionAudioUrl = sec.audio_file
    ? mediaUrl(ctx.urlMap, ctx.baseDir, sec.audio_file)
    : ctx.defaultSectionAudio || null;
  const sectionImageUrl = sec.chart_file || sec.image_file
    ? mediaUrl(ctx.urlMap, ctx.baseDir, sec.chart_file || sec.image_file)
    : ctx.defaultSectionImage || null;

  const passageText = sec.passage_text || ctx.passageText || null;
  const questions = (sec.questions || []).map((q) =>
    mapQuestion(q, {
      ...ctx,
      sectionType,
      sectionAudioUrl,
      sectionImageUrl,
      passageText,
    }),
  );

  return {
    section_name: sec.title,
    section_type: sectionType,
    sub_type: null,
    time_limit_minutes: sec.duration_minutes ?? ctx.defaultDuration ?? 30,
    order_number: orderNumber,
    instructions: sec.instructions || null,
    question_types_allowed: [...new Set(questions.map((x) => x.ui_type))],
    task_count: 1,
    questions,
  };
}

function splitSpeakingWriting(sec, ctx, startOrder) {
  const speakingQs = [];
  const writingQs = [];
  for (const q of sec.questions || []) {
    const mapped = mapUiType(q.type);
    if (isSpeakingUi(mapped.ui_type)) speakingQs.push(q);
    else if (isWritingUi(mapped.ui_type) || mapped.ui_type === "Opinion") writingQs.push(q);
    else speakingQs.push(q);
  }

  const totalMins = sec.duration_minutes ?? 45;
  const speakMins = Math.max(1, Math.round(totalMins * (25 / 45)));
  const writeMins = Math.max(1, totalMins - speakMins);

  const speakSec = mapSection(
    {
      ...sec,
      title: "Speaking (PTE S&W)",
      duration_minutes: speakMins,
      questions: speakingQs,
    },
    ctx,
    startOrder,
  );
  speakSec.section_type = "speaking";

  const writeSec = mapSection(
    {
      ...sec,
      title: "Writing (PTE S&W)",
      duration_minutes: writeMins,
      questions: writingQs,
      audio_file: null,
    },
    ctx,
    startOrder + 1,
  );
  writeSec.section_type = "writing";
  writeSec.sub_type = "Task 2";

  return [speakSec, writeSec];
}

function buildPackFromFolder(folderName, displayId, overrides = {}) {
  const baseDir = path.join(HANDOFF_ROOT, folderName);
  const data = readJson(path.join(baseDir, "questions.json"));
  const meta = data.meta || {};
  const urlMap = overrides.urlMap;

  const ctx = {
    urlMap,
    baseDir,
    difficulty: meta.difficulty || "medium",
    defaultSectionAudio: meta.audio_file
      ? mediaUrl(urlMap, baseDir, meta.audio_file)
      : null,
    defaultSectionImage: meta.chart_file
      ? mediaUrl(urlMap, baseDir, meta.chart_file)
      : meta.describe_image_chart
        ? mediaUrl(urlMap, baseDir, meta.describe_image_chart)
        : null,
  };

  const sections = [];
  let order = 1;
  for (const sec of data.sections || []) {
    const kind = inferSectionType(sec.title);
    if (kind === "speaking_writing") {
      const split = splitSpeakingWriting(sec, ctx, order);
      sections.push(...split);
      order += split.length;
    } else {
      sections.push(mapSection(sec, ctx, order++));
    }
  }

  const examType = (meta.exam || "IELTS").toUpperCase() === "PTE" ? "PTE" : "IELTS";
  const category =
    meta.mode === "full_mock" || overrides.test_category === "full_mock"
      ? "full_mock"
      : "singular_module";

  return {
    display_id: displayId,
    source: folderName,
    title: overrides.title || meta.title,
    exam_type: examType,
    test_category: category,
    total_duration: overrides.total_duration ?? meta.duration_minutes ?? 60,
    difficulty_level: meta.difficulty || "medium",
    sections,
  };
}

function buildIeltsFull(urlMap) {
  const packs = [
    buildPackFromFolder("01_IELTS_Listening", "tmp_l", { urlMap }),
    buildPackFromFolder("02_IELTS_Reading", "tmp_r", { urlMap }),
    buildPackFromFolder("03_IELTS_Writing", "tmp_w", { urlMap }),
    buildPackFromFolder("04_IELTS_Speaking", "tmp_s", { urlMap }),
  ];
  const sections = packs.flatMap((p, i) =>
    p.sections.map((s) => ({
      ...s,
      order_number: i + 1,
    })),
  );
  return {
    display_id: DISPLAY_IDS.ielts_full,
    source: "05_IELTS_Full_Mock (composed from 01–04)",
    title: "IELTS Academic Full Mock — Set A",
    exam_type: "IELTS",
    test_category: "full_mock",
    total_duration: 164,
    difficulty_level: "medium",
    sections,
  };
}

async function resolveCreatedBy(client) {
  const admin = await client.query(
    `SELECT id FROM users WHERE role = 'admin' ORDER BY created_at ASC LIMIT 1`,
  );
  if (admin.rows[0]) return admin.rows[0].id;
  const any = await client.query(`SELECT id FROM users ORDER BY created_at ASC LIMIT 1`);
  if (any.rows[0]) return any.rows[0].id;
  throw new Error("No users in DB. Register/login once (or create an admin) then re-run seed.");
}

async function insertQuestion(client, sectionId, q, orderNumber) {
  await client.query(
    `INSERT INTO questions (
      section_id, question_type, sub_question_type, passage_text, question_text, word_limit_instruction,
      options, correct_answer, content, audio_url, image_url, order_number, marks, difficulty,
      min_words, max_words, prep_time_seconds, record_time_seconds, tags
    ) VALUES (
      $1::uuid,$2,$3,$4,$5,$6,$7::jsonb,$8::jsonb,$9::jsonb,$10,$11,$12,$13,$14::public.difficulty_enum,
      $15,$16,$17,$18,$19::jsonb
    )`,
    [
      sectionId,
      q.question_type,
      q.sub_question_type,
      q.passage_text,
      q.question_text,
      q.word_limit_instruction,
      JSON.stringify(q.options ?? []),
      JSON.stringify(q.correct_answer ?? {}),
      JSON.stringify(q.content ?? {}),
      q.audio_url,
      q.image_url,
      orderNumber,
      q.marks ?? 1,
      q.difficulty || "medium",
      q.min_words ?? 0,
      q.max_words ?? 0,
      q.prep_time_seconds ?? 0,
      q.record_time_seconds ?? 0,
      JSON.stringify(q.tags ?? []),
    ],
  );
}

async function seedPack(client, pack, createdBy) {
  const testRes = await client.query(
    `INSERT INTO tests (
      display_id, title, total_duration, exam_type, test_category, difficulty_level,
      passing_score, min_required_band, is_published, is_premium, created_by
    ) VALUES (
      $1,$2,$3,$4::public.test_type_enum,$5::public.test_category_enum,$6::public.difficulty_enum,
      $7,$8,$9,$10,$11::uuid
    ) RETURNING id, display_id, title`,
    [
      pack.display_id,
      pack.title,
      pack.total_duration,
      pack.exam_type,
      pack.test_category,
      pack.difficulty_level || "medium",
      6.5,
      6.0,
      PUBLISH,
      false,
      createdBy,
    ],
  );
  const testId = testRes.rows[0].id;
  let qCount = 0;
  let mediaQs = 0;

  for (const sec of pack.sections) {
    const secRes = await client.query(
      `INSERT INTO test_sections (
        test_id, section_name, section_type, sub_type, time_limit_minutes, order_number,
        instructions, question_types_allowed, task_count
      ) VALUES (
        $1::uuid,$2,$3::public.section_type_enum,$4,$5,$6,$7,$8::jsonb,$9
      ) RETURNING id`,
      [
        testId,
        sec.section_name,
        sec.section_type,
        sec.sub_type,
        sec.time_limit_minutes,
        sec.order_number,
        sec.instructions,
        JSON.stringify(sec.question_types_allowed ?? []),
        sec.task_count ?? 1,
      ],
    );
    const sectionId = secRes.rows[0].id;
    let oi = 1;
    for (const question of sec.questions || []) {
      await insertQuestion(client, sectionId, question, oi++);
      qCount += 1;
      if (question.audio_url || question.image_url) mediaQs += 1;
    }
  }

  return {
    ...testRes.rows[0],
    sections: pack.sections.length,
    questions: qCount,
    with_media: mediaQs,
    source: pack.source,
  };
}

async function main() {
  if (!fs.existsSync(HANDOFF_ROOT)) {
    throw new Error(`Handoff folder missing: ${HANDOFF_ROOT}`);
  }

  console.log("Handoff real-tests seed");
  console.log("Root:", HANDOFF_ROOT);
  console.log("is_published:", PUBLISH);

  const urlMap = await ensureAssetsUploaded();

  const packs = [
    buildPackFromFolder("01_IELTS_Listening", DISPLAY_IDS.listening, { urlMap }),
    buildPackFromFolder("02_IELTS_Reading", DISPLAY_IDS.reading, { urlMap }),
    buildPackFromFolder("03_IELTS_Writing", DISPLAY_IDS.writing, { urlMap }),
    buildPackFromFolder("04_IELTS_Speaking", DISPLAY_IDS.speaking, { urlMap }),
    buildIeltsFull(urlMap),
    buildPackFromFolder("06_PTE_Full_Mock", DISPLAY_IDS.pte_full, {
      urlMap,
      test_category: "full_mock",
      title: "PTE Academic Full Mock — Set A",
    }),
  ];

  // Sanity: every listening/writing chart question should have HTTPS media where expected
  for (const pack of packs) {
    for (const sec of pack.sections) {
      for (const q of sec.questions) {
        if (sec.section_type === "listening" && !q.audio_url) {
          console.warn(`WARN: ${pack.display_id} / ${sec.section_name} Q missing audio_url`);
        }
        if (q.sub_question_type === "chart_description" && !q.image_url) {
          console.warn(`WARN: ${pack.display_id} chart_description missing image_url`);
        }
      }
    }
  }

  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const createdBy = await resolveCreatedBy(client);

    const existing = await client.query(`SELECT display_id, title FROM tests ORDER BY created_at`);
    console.log(`Deleting ALL existing tests (${existing.rows.length})…`);
    const del = await client.query(`DELETE FROM tests RETURNING display_id`);
    if (del.rows.length) {
      console.log("Removed:", del.rows.map((r) => r.display_id).join(", "));
    }

    const results = [];
    for (const pack of packs) {
      const row = await seedPack(client, pack, createdBy);
      results.push(row);
      console.log(
        `✓ ${row.display_id} ← ${row.source} | ${row.title} | ${row.sections} sections / ${row.questions} Qs (${row.with_media} with media)`,
      );
    }

    await client.query("COMMIT");
    console.log("\nDone. Only the 6 handoff real tests remain in the DB (published=" + PUBLISH + ").");
    process.exit(0);
  } catch (err) {
    await client.query("ROLLBACK");
    console.error("SEED FAILED:", err.message);
    console.error(err);
    process.exit(1);
  } finally {
    client.release();
    await pool.end().catch(() => {});
  }
}

main();
