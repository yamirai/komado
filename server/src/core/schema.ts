// SPDX-License-Identifier: Apache-2.0
import type { Generated } from "kysely";

// Row types for the tables in migrations/index.ts. Booleans are 0/1 and JSON is text (D-057).

type Flag = 0 | 1;

export interface UserTable {
  id: string;
  oidc_issuer: string;
  oidc_subject: string;
  handle: string | null;
  display_name: string | null;
  created_at: string;
  updated_at: string;
}

/** A connection made by an invite: `requester_id` created the invite and `addressee_id` read it. */
export interface ConnectionTable {
  id: string;
  requester_id: string;
  addressee_id: string;
  pair_key: string;
  created_at: string;
}

export interface InviteTable {
  token_hash: string;
  user_id: string;
  expires_at: string;
  created_at: string;
}

export interface ThreadTable {
  id: string;
  owner_id: string;
  title: string;
  created_at: string;
  updated_at: string;
}

export type QuestionState = "open" | "clarifying" | "decided" | "delivered" | "cancelled";

export interface QuestionTable {
  id: string;
  thread_id: string;
  asker_id: string;
  recipient_id: string | null;
  card: string;
  card_hash: string;
  state: QuestionState;
  version: Generated<number>;
  session_id: string | null;
  created_at: string;
  updated_at: string;
}

export interface DecisionTable {
  id: string;
  question_id: string;
  card: string;
  option_id: string | null;
  done: Flag | null;
  note: string | null;
  via: "app" | "claude_session";
  decided_by: string | null;
  decided_at: string;
}

export interface ReplyTable {
  id: string;
  question_id: string;
  kind: "clarification" | "supplement";
  author_id: string;
  body: string;
  created_at: string;
}

export interface EventTable {
  seq: Generated<number>;
  user_id: string;
  type: string;
  entity_id: string;
  created_at: string;
}

export interface AssetTable {
  id: string;
  owner_id: string;
  question_id: string | null;
  kind: "image" | "html";
  media_type: string;
  size: number;
  sha256: string;
  uploaded: Generated<Flag>;
  created_at: string;
}

export interface SessionTable {
  id: string;
  user_id: string;
  access_hash: string;
  access_expires_at: string;
  refresh_hash: string;
  refresh_expires_at: string;
  created_at: string;
}

export interface RetiredHandleTable {
  handle: string;
  retired_at: string;
}

/** Requests that leave no row of their own, counted per user, kind and hour (D-123). */
export interface RequestCountTable {
  user_id: string;
  kind: "search";
  window_start: string;
  count: number;
}

export interface Database {
  users: UserTable;
  connections: ConnectionTable;
  invites: InviteTable;
  threads: ThreadTable;
  questions: QuestionTable;
  decisions: DecisionTable;
  replies: ReplyTable;
  events: EventTable;
  assets: AssetTable;
  sessions: SessionTable;
  retired_handles: RetiredHandleTable;
  request_counts: RequestCountTable;
}
