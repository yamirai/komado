// SPDX-License-Identifier: Apache-2.0
import type { Kysely } from "kysely";
import { hashToken } from "./auth/tokens";
import type { Schemas } from "./contract";
import { newId } from "./ids";
import { ProblemError } from "./problem";
import type { Database } from "./schema";
import { toUserSummary } from "./users";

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

/** Every asset the card points to. */
export function cardAssets(card: QuestionCard): { ref: AssetRef; slot: AssetRef["kind"] }[] {
  const slots: [AssetRef | undefined, AssetRef["kind"]][] = [[card.explainer, "html"]];
  for (const option of card.options ?? [])
    slots.push([option.image, "image"], [option.html, "html"]);
  for (const item of card.evidence ?? []) slots.push([item.image, "image"]);
  return slots
    .filter((entry): entry is [AssetRef, AssetRef["kind"]] => entry[0] !== undefined)
    .map(([ref, slot]) => ({ ref, slot }));
}

/** Stable across key order, so identical cards hash alike (used to merge duplicates, spec 6.7). */
export async function hashCard(card: QuestionCard): Promise<string> {
  const canonical = (value: unknown): unknown =>
    Array.isArray(value)
      ? value.map(canonical)
      : value && typeof value === "object"
        ? Object.fromEntries(
            Object.keys(value)
              .sort()
              .map((key) => [key, canonical((value as Record<string, unknown>)[key])]),
          )
        : value;
  return hashToken(JSON.stringify(canonical(card)));
}

export interface NewQuestion {
  askerId: string;
  card: QuestionCard;
  sessionId?: string;
  now: string;
}

/** Stores a question for a connected recipient; returns its ID. */
export async function createQuestion(
  db: Kysely<Database>,
  { askerId, card, sessionId, now }: NewQuestion,
): Promise<string> {
  checkCard(card);

  const recipient = await db
    .selectFrom("users")
    .innerJoin("connections", (join) =>
      join.on((eb) =>
        eb.or([
          eb.and([
            eb("connections.requester_id", "=", askerId),
            eb("connections.addressee_id", "=", eb.ref("users.id")),
          ]),
          eb.and([
            eb("connections.addressee_id", "=", askerId),
            eb("connections.requester_id", "=", eb.ref("users.id")),
          ]),
        ]),
      ),
    )
    .select("users.id")
    .where("users.handle", "=", card.to)
    .where("connections.state", "=", "connected")
    .executeTakeFirst();
  if (!recipient) {
    throw new ProblemError(
      422,
      "recipient_not_connected",
      "Questions can only be sent to a user you are connected with",
    );
  }

  const assets = cardAssets(card);
  if (assets.length > 0) {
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

  let threadId = card.thread.id;
  if (threadId) {
    const thread = await db
      .selectFrom("threads")
      .select("id")
      .where("id", "=", threadId)
      .where("owner_id", "=", askerId)
      .executeTakeFirst();
    if (!thread) throw new ProblemError(404, "thread_not_found", "No such thread");
  } else {
    threadId = newId("thr");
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

  const id = newId("qst");
  const stored: QuestionCard = { ...card, thread: { ...card.thread, id: threadId } };
  await db
    .insertInto("questions")
    .values({
      id,
      thread_id: threadId,
      asker_id: askerId,
      recipient_id: recipient.id,
      card: JSON.stringify(stored),
      card_hash: await hashCard(card),
      state: "open",
      session_id: sessionId ?? null,
      created_at: now,
      updated_at: now,
    })
    .execute();
  if (assets.length > 0) {
    await db
      .updateTable("assets")
      .set({ question_id: id })
      .where(
        "id",
        "in",
        assets.map((a) => a.ref.id),
      )
      .execute();
  }
  return id;
}

/** The question as `viewerId` sees it; the asking session is shown to the asker only. */
export async function loadQuestion(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Question> {
  const row = await db
    .selectFrom("questions as q")
    .innerJoin("users as a", "a.id", "q.asker_id")
    .leftJoin("users as r", "r.id", "q.recipient_id")
    .select([
      "q.id",
      "q.thread_id",
      "q.card",
      "q.state",
      "q.version",
      "q.session_id",
      "q.forwarded_from",
      "q.created_at",
      "q.updated_at",
      "a.id as a_id",
      "a.handle as a_handle",
      "a.display_name as a_display_name",
      "a.away as a_away",
      "a.discoverable as a_discoverable",
      "r.id as r_id",
      "r.handle as r_handle",
      "r.display_name as r_display_name",
      "r.away as r_away",
      "r.discoverable as r_discoverable",
    ])
    .where("q.id", "=", id)
    .executeTakeFirstOrThrow();
  const summary = (p: "a" | "r") => {
    const handle = row[`${p}_handle`];
    const userId = row[`${p}_id`];
    if (userId === null || handle === null) return undefined;
    return toUserSummary({
      id: userId,
      handle,
      display_name: row[`${p}_display_name`],
      away: row[`${p}_away`] ?? 0,
      discoverable: row[`${p}_discoverable`] ?? 0,
    });
  };
  const asker = summary("a");
  if (!asker) throw new Error(`question ${row.id} has an asker without an ID`);
  const recipient = summary("r");
  const forwardedIds = JSON.parse(row.forwarded_from) as string[];
  const forwardedFrom =
    forwardedIds.length === 0
      ? []
      : (
          await db
            .selectFrom("users")
            .select(["id", "handle", "display_name", "away", "discoverable"])
            .where("id", "in", forwardedIds)
            .execute()
        )
          .filter((u): u is typeof u & { handle: string } => u.handle !== null)
          .sort((x, y) => forwardedIds.indexOf(x.id) - forwardedIds.indexOf(y.id))
          .map(toUserSummary);
  return {
    id: row.id,
    threadId: row.thread_id,
    card: JSON.parse(row.card) as QuestionCard,
    state: row.state,
    version: Number(row.version),
    asker,
    ...(recipient ? { recipient } : {}),
    forwardedFrom,
    ...(row.session_id !== null && viewerId === asker.userId ? { sessionId: row.session_id } : {}),
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

/** Whether `userId` is a party: the asker, the recipient or someone it was forwarded through (spec 6.5). */
export function isParty(
  row: { asker_id: string; recipient_id: string | null; forwarded_from: string },
  userId: string,
): boolean {
  return (
    row.asker_id === userId ||
    row.recipient_id === userId ||
    (JSON.parse(row.forwarded_from) as string[]).includes(userId)
  );
}

/** The question with its thread and decision, for a party only; everyone else gets the same 404. */
export async function loadQuestionDetail(
  db: Kysely<Database>,
  id: string,
  viewerId: string,
): Promise<Schemas["QuestionDetail"]> {
  const row = await db
    .selectFrom("questions")
    .select(["id", "thread_id", "asker_id", "recipient_id", "forwarded_from"])
    .where("id", "=", id)
    .executeTakeFirst();
  if (!row || !isParty(row, viewerId)) {
    throw new ProblemError(404, "question_not_found", "No such question");
  }
  const [question, thread, decision] = await Promise.all([
    loadQuestion(db, id, viewerId),
    db
      .selectFrom("threads")
      .select(["id", "title"])
      .where("id", "=", row.thread_id)
      .executeTakeFirstOrThrow(),
    loadDecision(db, id),
  ]);
  return { question, thread, replies: [], ...(decision ? { decision } : {}) };
}

/** The recorded decision on a question, if any. */
export async function loadDecision(
  db: Kysely<Database>,
  questionId: string,
): Promise<Schemas["Decision"] | undefined> {
  const row = await db
    .selectFrom("decisions as d")
    .leftJoin("users as u", "u.id", "d.decided_by")
    .select([
      "d.id",
      "d.question_id",
      "d.card",
      "d.option_id",
      "d.done",
      "d.note",
      "d.via",
      "d.decided_at",
      "u.id as u_id",
      "u.handle",
      "u.display_name",
      "u.away",
      "u.discoverable",
    ])
    .where("d.question_id", "=", questionId)
    .executeTakeFirst();
  if (!row) return undefined;
  const decidedBy =
    row.u_id !== null && row.handle !== null
      ? toUserSummary({
          id: row.u_id,
          handle: row.handle,
          display_name: row.display_name,
          away: row.away ?? 0,
          discoverable: row.discoverable ?? 0,
        })
      : undefined;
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
