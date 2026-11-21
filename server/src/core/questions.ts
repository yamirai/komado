// SPDX-License-Identifier: Apache-2.0
import { type Kysely, type Selectable } from "kysely";
import { attachToQuestion } from "./assets/lifecycle";
import { hashToken } from "./auth/tokens";
import { connectedUserId } from "./connections";
import type { Schemas } from "./contract";
import { type EventRow, emitRows, emitToParties } from "./events";
import { newId } from "./ids";
import { checkQuestionRate, type Limits } from "./limits";
import { ProblemError, questionNotFound } from "./problem";
import { isoBefore } from "./time";
import { inListChunks } from "./db-limits";
import { rejectSecrets } from "./secrets";
import type { Database, DecisionTable } from "./schema";
import { decisionsFor, questionsFor } from "./scope";
import { loadSummaries } from "./users";
import { loadReplies } from "./replies";

type QuestionCard = Schemas["QuestionCard"];
type AssetRef = Schemas["AssetRef"];
export type Question = Schemas["Question"];

const invalidCard = (detail: string) =>
  new ProblemError(422, "invalid_card", "The question card is not consistent", detail);

/** Rules that span fields of the card, which the JSON Schema cannot express (spec 5). */
export function checkCard(card: QuestionCard): void {
  if (card.kind === "choice") {
    if (!card.options) throw invalidCard("A choice question needs 2 to 4 options");
    const ids = card.options.map((o) => o.id);
    if (new Set(ids).size !== ids.length) throw invalidCard("Option IDs must be unique");
    if (card.options.filter((o) => o.recommended).length > 1) {
      throw invalidCard("At most one option can be recommended");
    }
    if (card.options.some((o) => o.recommendReason !== undefined && !o.recommended)) {
      throw invalidCard("Only the recommended option has a reason");
    }
  } else if (card.options) {
    throw invalidCard(`A ${card.kind} question has no options`);
  }
}

/** Every asset the card points to, with the kind its slot takes. */
export function cardAssets(card: QuestionCard): { ref: AssetRef; slot: AssetRef["kind"] }[] {
  const out: { ref: AssetRef; slot: AssetRef["kind"] }[] = [];
  const add = (ref: AssetRef | undefined, slot: AssetRef["kind"]) => {
    if (ref) out.push({ ref, slot });
  };
  add(card.explainer, "html");
  for (const option of card.options ?? []) {
    add(option.image, "image");
    add(option.html, "html");
  }
  for (const item of card.evidence ?? []) add(item.image, "image");
  return out;
}

function canonical(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(canonical);
  if (value && typeof value === "object") {
    const entries = Object.entries(value as Record<string, unknown>);
    return Object.fromEntries(
      entries.sort(([a], [b]) => (a < b ? -1 : 1)).map(([k, v]) => [k, canonical(v)]),
    );
  }
  return value;
}

/** Stable across key order, so identical cards hash alike (used to merge duplicates, spec 6.7). */
export function hashCard(card: QuestionCard): Promise<string> {
  return hashToken(JSON.stringify(canonical(card)));
}

async function checkAssets(
  db: Kysely<Database>,
  askerId: string,
  assets: { ref: AssetRef; slot: AssetRef["kind"] }[],
): Promise<void> {
  if (assets.length === 0) return;
  const stored = new Map(
    (
      await db
        .selectFrom("assets")
        .select(["id", "kind", "media_type", "size", "sha256"])
        .where("id", "in", [...new Set(assets.map((a) => a.ref.id))])
        .where("owner_id", "=", askerId)
        .where("uploaded", "=", 1)
        .execute()
    ).map((row) => [row.id, row]),
  );
  // The card's description of each file must match what was uploaded, and the slot must take
  // its kind, so HTML can never be shown as an image or the other way round.
  for (const { ref, slot } of assets) {
    const row = stored.get(ref.id);
    if (!row) throw invalidCard("Every image and HTML file must be one you uploaded");
    const matches =
      row.kind === ref.kind &&
      row.media_type === ref.mediaType &&
      Number(row.size) === ref.size &&
      row.sha256 === ref.sha256;
    if (!matches) throw invalidCard(`Asset ${ref.id} does not match the uploaded file`);
    if (ref.kind !== slot)
      throw invalidCard(`Asset ${ref.id} is ${ref.kind}, but the slot takes ${slot}`);
  }
}

export interface NewQuestion {
  askerId: string;
  card: QuestionCard;
  sessionId?: string;
  now: Date;
  limits: Limits;
}

/**
 * Stores a question for a connected recipient and returns its ID. An identical card sent again to
 * the same recipient within the duplicate window returns the first question instead (spec 6.7).
 */
export async function createQuestion(
  db: Kysely<Database>,
  { askerId, card, sessionId, now: clock, limits }: NewQuestion,
): Promise<string> {
  const now = clock.toISOString();
  checkCard(card);
  rejectSecrets(card);
  const recipientId = await connectedUserId(db, askerId, card.to);
  if (!recipientId) {
    throw new ProblemError(
      422,
      "recipient_not_connected",
      "Questions can only be sent to a user you are connected with",
    );
  }
  const cardHash = await hashCard(card);
  const duplicate = await db
    .selectFrom("questions")
    .select("id")
    .where("asker_id", "=", askerId)
    .where("card_hash", "=", cardHash)
    .where("recipient_id", "=", recipientId)
    .where("state", "=", "open")
    .where("created_at", ">", isoBefore(clock, limits.duplicateWindowSeconds))
    .executeTakeFirst();
  if (duplicate) return duplicate.id;
  // A merged duplicate does not count against the limits.
  await checkQuestionRate(db, limits, askerId, sessionId, clock);
  const assets = cardAssets(card);
  // Both run at once, but their errors are reported in a fixed order: assets, then the thread.
  const [assetCheck, threadLookup] = await Promise.allSettled([
    checkAssets(db, askerId, assets),
    card.thread.id
      ? db
          .selectFrom("threads")
          .select("id")
          .where("id", "=", card.thread.id)
          .where("owner_id", "=", askerId)
          .executeTakeFirst()
      : Promise.resolve(undefined),
  ]);
  if (assetCheck.status === "rejected") throw assetCheck.reason;
  if (threadLookup.status === "rejected") throw threadLookup.reason;
  const existingThread = threadLookup.value;
  if (card.thread.id && !existingThread) {
    throw new ProblemError(404, "thread_not_found", "No such thread");
  }

  const threadId = existingThread?.id ?? newId("thr");
  const id = newId("qst");
  if (!existingThread) {
    await db
      .insertInto("threads")
      .values({
        id: threadId,
        owner_id: askerId,
        title: card.thread.title,
        created_at: now,
        updated_at: now,
      })
      .execute();
  }
  try {
    await db
      .insertInto("questions")
      .values({
        id,
        thread_id: threadId,
        asker_id: askerId,
        recipient_id: recipientId,
        card: JSON.stringify({ ...card, thread: { ...card.thread, id: threadId } }),
        card_hash: cardHash,
        state: "open",
        session_id: sessionId ?? null,
        created_at: now,
        updated_at: now,
      })
      .execute();
    await db
      .insertInto("question_parties")
      .values([
        { question_id: id, user_id: askerId, role: "asker", position: 0 },
        { question_id: id, user_id: recipientId, role: "recipient", position: 1 },
      ])
      .execute();
    await attachToQuestion(
      db,
      assets.map((a) => a.ref.id),
      id,
    );
  } catch (error) {
    // D1 has no transactions: remove what was written, so no question is left without its parties.
    await db.deleteFrom("questions").where("id", "=", id).execute();
    if (!existingThread) await db.deleteFrom("threads").where("id", "=", threadId).execute();
    throw error;
  }
  await emitToParties(db, id, "question", now);
  return id;
}

/** The question for a party; undefined for everyone else, as for a missing question. */
export async function findQuestion(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Question | undefined> {
  const [row, parties] = await Promise.all([
    questionsFor(db, viewerId).selectAll().where("q.id", "=", id).executeTakeFirst(),
    db
      .selectFrom("question_parties")
      .select(["user_id", "role", "position"])
      .where("question_id", "=", id)
      // Empty for a non-party, so nothing about other people's questions is read for them.
      .where(({ exists, selectFrom }) =>
        exists(
          selectFrom("question_parties as v")
            .select("v.user_id")
            .where("v.question_id", "=", id)
            .where("v.user_id", "=", viewerId),
        ),
      )
      .orderBy("position")
      .execute(),
  ]);
  if (!row) return undefined;
  const summaries = await loadSummaries(
    db,
    parties.map((p) => p.user_id),
  );
  const asker = summaries.get(row.asker_id);
  if (!asker) throw new Error(`question ${row.id} has an asker without an ID`);
  const recipient = row.recipient_id === null ? undefined : summaries.get(row.recipient_id);
  return {
    id: row.id,
    threadId: row.thread_id,
    card: JSON.parse(row.card) as QuestionCard,
    state: row.state,
    version: Number(row.version),
    asker,
    ...(recipient ? { recipient } : {}),
    forwardedFrom: parties
      .filter((p) => p.role === "forwarder")
      .flatMap((p) => summaries.get(p.user_id) ?? []),
    // The asking session is the asker's own information.
    ...(row.session_id !== null && viewerId === row.asker_id ? { sessionId: row.session_id } : {}),
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

/** Like findQuestion, but 404 for anyone who is not a party. */
export async function loadQuestion(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Question> {
  const question = await findQuestion(db, id, viewerId);
  if (!question) throw questionNotFound();
  return question;
}

/** The recorded decision on a question, if any, for a party of it. */
export async function loadDecision(
  db: Kysely<Database>,
  questionId: string,
  viewerId: string,
): Promise<Schemas["Decision"] | undefined> {
  const row = await decisionsFor(db, viewerId)
    .selectAll()
    .where("d.question_id", "=", questionId)
    .executeTakeFirst();
  if (!row) return undefined;
  const summaries = await loadSummaries(db, row.decided_by === null ? [] : [row.decided_by]);
  return toDecision(row, summaries);
}

function toDecision(
  row: Selectable<DecisionTable>,
  summaries: Map<string, Schemas["UserSummary"]>,
): Schemas["Decision"] {
  const decidedBy = row.decided_by === null ? undefined : summaries.get(row.decided_by);
  return {
    id: row.id,
    questionId: row.question_id,
    card: JSON.parse(row.card) as QuestionCard,
    ...(row.option_id === null ? {} : { optionId: row.option_id }),
    ...(row.done === null ? {} : { done: row.done === 1 }),
    ...(row.note === null ? {} : { note: row.note }),
    via: row.via,
    ...(decidedBy ? { decidedBy } : {}),
    decidedAt: row.decided_at,
  };
}

/** Decisions read per round of a search, and the most rounds one search makes. */
const SEARCH_PAGE = 500;
const SEARCH_PAGES = 20;

/**
 * The viewer's decisions whose title or thread name contains `query`, ignoring case, newest first
 * (spec 6.4). The card is stored as JSON text and JSON functions differ between SQLite and
 * PostgreSQL, so the viewer's decisions are read newest first a page at a time, each page after the
 * last one read, and matched on the two fields until `limit` are found or the most recent
 * SEARCH_PAGE × SEARCH_PAGES have been looked at.
 */
export async function searchDecisions(
  db: Kysely<Database>,
  viewerId: string,
  query: string,
  limit: number,
): Promise<Schemas["Decision"][]> {
  const needle = query.trim().toLocaleLowerCase();
  const matches = (row: Selectable<DecisionTable>) => {
    if (!needle) return true;
    const card = JSON.parse(row.card) as QuestionCard;
    return (
      card.title.toLocaleLowerCase().includes(needle) ||
      card.thread.title.toLocaleLowerCase().includes(needle)
    );
  };
  const found: Selectable<DecisionTable>[] = [];
  let after: { decided_at: string; id: string } | undefined;
  for (let round = 0; round < SEARCH_PAGES && found.length < limit; round++) {
    let pageQuery = decisionsFor(db, viewerId).selectAll();
    if (after) {
      const last = after;
      pageQuery = pageQuery.where((eb) =>
        eb.or([
          eb("d.decided_at", "<", last.decided_at),
          eb.and([eb("d.decided_at", "=", last.decided_at), eb("d.id", "<", last.id)]),
        ]),
      );
    }
    const page = await pageQuery
      .orderBy("d.decided_at", "desc")
      .orderBy("d.id", "desc")
      .limit(SEARCH_PAGE)
      .execute();
    found.push(...page.filter(matches).slice(0, limit - found.length));
    if (page.length < SEARCH_PAGE) break;
    after = page[page.length - 1];
  }
  const deciders = [
    ...new Set(found.flatMap((row) => (row.decided_by === null ? [] : [row.decided_by]))),
  ];
  const summaries = await loadSummaries(db, deciders);
  return found.map((row) => toDecision(row, summaries));
}

/** The question with its thread and decision, for a party only. */
export async function loadQuestionDetail(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Schemas["QuestionDetail"]> {
  const question = await loadQuestion(db, id, viewerId);
  const [thread, decision, replies] = await Promise.all([
    db
      .selectFrom("threads")
      .select(["id", "title"])
      .where("id", "=", question.threadId)
      .executeTakeFirstOrThrow(),
    loadDecision(db, id, viewerId),
    loadReplies(db, viewerId, { questionId: id }),
  ]);
  return { question, thread, replies, ...(decision ? { decision } : {}) };
}

/**
 * Deletes questions and tells every other party (spec 6.6, D-060). The question's decision, parties
 * and attachments go with it through the foreign keys; files in storage are the caller's to remove.
 */
export async function deleteQuestions(
  db: Kysely<Database>,
  ids: string[],
  actorId: string | null,
  now: string,
): Promise<void> {
  for (const chunk of inListChunks(ids)) {
    const parties = await db
      .selectFrom("question_parties")
      .select(["question_id", "user_id"])
      .where("question_id", "in", chunk)
      .execute();
    await db.deleteFrom("questions").where("id", "in", chunk).execute();
    const rows: EventRow[] = parties
      .filter((p) => p.user_id !== actorId)
      .map((p) => ({ userId: p.user_id, type: "question_deleted", entityId: p.question_id }));
    await emitRows(db, rows, now);
  }
}
