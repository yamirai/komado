// SPDX-License-Identifier: Apache-2.0
import { type Kysely, PostgresAdapter, sql } from "kysely";
import type { Migration } from "kysely/migration";

// Portable types across D1, PostgreSQL and SQLite (D-006, D-057): text IDs and ISO 8601 text
// timestamps, 0/1 integers for booleans, JSON stored as text.

// The only dialect-specific column: events need a database-assigned sequence for the /sync cursor.
function sequenceType(db: Kysely<any>) {
  return db.getExecutor().adapter instanceof PostgresAdapter
    ? sql`bigint generated always as identity primary key`
    : sql`integer primary key autoincrement`;
}

// Bundled as code because Workers cannot read migration files from disk.
export const migrations: Record<string, Migration> = {
  "0001_initial": {
    async up(db: Kysely<any>) {
      await db.schema
        .createTable("users")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("oidc_issuer", "text", (c) => c.notNull())
        .addColumn("oidc_subject", "text", (c) => c.notNull())
        .addColumn("handle", "text", (c) => c.unique())
        .addColumn("display_name", "text")
        .addColumn("discoverable", "integer", (c) => c.notNull().defaultTo(1))
        .addColumn("away", "integer", (c) => c.notNull().defaultTo(0))
        .addColumn("created_at", "text", (c) => c.notNull())
        .addColumn("updated_at", "text", (c) => c.notNull())
        .addUniqueConstraint("users_oidc_unique", ["oidc_issuer", "oidc_subject"])
        .execute();

      await db.schema
        .createTable("connections")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("requester_id", "text", (c) =>
          c.notNull().references("users.id").onDelete("cascade"),
        )
        .addColumn("addressee_id", "text", (c) =>
          c.notNull().references("users.id").onDelete("cascade"),
        )
        // The two user IDs in sorted order, so a pair has one row whichever side started it.
        .addColumn("pair_key", "text", (c) => c.notNull().unique())
        .addColumn("state", "text", (c) => c.notNull())
        .addColumn("blocked_by", "text", (c) => c.references("users.id").onDelete("cascade"))
        .addColumn("created_at", "text", (c) => c.notNull())
        .addColumn("updated_at", "text", (c) => c.notNull())
        .execute();

      await db.schema
        .createTable("invites")
        .addColumn("token_hash", "text", (c) => c.primaryKey())
        .addColumn("user_id", "text", (c) => c.notNull().references("users.id").onDelete("cascade"))
        .addColumn("expires_at", "text", (c) => c.notNull())
        .addColumn("created_at", "text", (c) => c.notNull())
        .execute();

      await db.schema
        .createTable("threads")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("owner_id", "text", (c) =>
          c.notNull().references("users.id").onDelete("cascade"),
        )
        .addColumn("title", "text", (c) => c.notNull())
        .addColumn("created_at", "text", (c) => c.notNull())
        .addColumn("updated_at", "text", (c) => c.notNull())
        .execute();

      await db.schema
        .createTable("questions")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("thread_id", "text", (c) =>
          c.notNull().references("threads.id").onDelete("cascade"),
        )
        .addColumn("asker_id", "text", (c) =>
          c.notNull().references("users.id").onDelete("cascade"),
        )
        // Cleared when the recipient deletes the account; shown as an invalid recipient (D-060).
        .addColumn("recipient_id", "text", (c) => c.references("users.id").onDelete("set null"))
        .addColumn("card", "text", (c) => c.notNull())
        .addColumn("card_hash", "text", (c) => c.notNull())
        .addColumn("state", "text", (c) => c.notNull())
        .addColumn("version", "integer", (c) => c.notNull().defaultTo(1))
        .addColumn("session_id", "text")
        .addColumn("created_at", "text", (c) => c.notNull())
        .addColumn("updated_at", "text", (c) => c.notNull())
        .execute();
      await db.schema
        .createIndex("questions_recipient_state")
        .on("questions")
        .columns(["recipient_id", "state"])
        .execute();
      await db.schema.createIndex("questions_asker").on("questions").column("asker_id").execute();

      // Who may read a question (spec 6.5, D-064): the asker, the current recipient, and former
      // recipients who forwarded it; `position` orders the recipients.
      await db.schema
        .createTable("question_parties")
        .addColumn("question_id", "text", (c) =>
          c.notNull().references("questions.id").onDelete("cascade"),
        )
        .addColumn("user_id", "text", (c) => c.notNull().references("users.id").onDelete("cascade"))
        .addColumn("role", "text", (c) => c.notNull())
        .addColumn("position", "integer", (c) => c.notNull())
        .addPrimaryKeyConstraint("question_parties_pk", ["question_id", "user_id"])
        .execute();
      await db.schema
        .createIndex("question_parties_user")
        .on("question_parties")
        .column("user_id")
        .execute();

      await db.schema
        .createTable("decisions")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("question_id", "text", (c) =>
          c.notNull().unique().references("questions.id").onDelete("cascade"),
        )
        // The question card as of the decision (spec 6.5).
        .addColumn("card", "text", (c) => c.notNull())
        .addColumn("option_id", "text")
        .addColumn("done", "integer")
        .addColumn("note", "text")
        .addColumn("via", "text", (c) => c.notNull())
        // Cleared when the decider deletes the account; the decision stays for the asker (D-060).
        .addColumn("decided_by", "text", (c) => c.references("users.id").onDelete("set null"))
        .addColumn("decided_at", "text", (c) => c.notNull())
        .execute();

      await db.schema
        .createTable("events")
        .addColumn("seq", sequenceType(db))
        // The user who may see this event; one row per party (spec 6.5).
        .addColumn("user_id", "text", (c) => c.notNull().references("users.id").onDelete("cascade"))
        .addColumn("type", "text", (c) => c.notNull())
        .addColumn("entity_id", "text", (c) => c.notNull())
        .addColumn("created_at", "text", (c) => c.notNull())
        .execute();
      await db.schema
        .createIndex("events_user_seq")
        .on("events")
        .columns(["user_id", "seq"])
        .execute();

      await db.schema
        .createTable("assets")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("owner_id", "text", (c) =>
          c.notNull().references("users.id").onDelete("cascade"),
        )
        .addColumn("question_id", "text", (c) => c.references("questions.id").onDelete("cascade"))
        .addColumn("kind", "text", (c) => c.notNull())
        .addColumn("media_type", "text", (c) => c.notNull())
        .addColumn("size", "integer", (c) => c.notNull())
        .addColumn("sha256", "text", (c) => c.notNull())
        .addColumn("uploaded", "integer", (c) => c.notNull().defaultTo(0))
        .addColumn("created_at", "text", (c) => c.notNull())
        .execute();
    },
  },
  "0002_sessions": {
    async up(db: Kysely<any>) {
      // Only SHA-256 hashes of the tokens are stored (D-058).
      await db.schema
        .createTable("sessions")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("user_id", "text", (c) => c.notNull().references("users.id").onDelete("cascade"))
        .addColumn("access_hash", "text", (c) => c.notNull().unique())
        .addColumn("access_expires_at", "text", (c) => c.notNull())
        .addColumn("refresh_hash", "text", (c) => c.notNull().unique())
        .addColumn("refresh_expires_at", "text", (c) => c.notNull())
        .addColumn("created_at", "text", (c) => c.notNull())
        .execute();
    },
  },
  "0003_retired_handles": {
    async up(db: Kysely<any>) {
      // IDs of deleted accounts, which can never be set again (D-062).
      await db.schema
        .createTable("retired_handles")
        .addColumn("handle", "text", (c) => c.primaryKey())
        .addColumn("retired_at", "text", (c) => c.notNull())
        .execute();
    },
  },
  "0004_foreign_key_indexes": {
    async up(db: Kysely<any>) {
      // Foreign keys without an index make cascades and lookups by user scan the whole table.
      const indexes: [string, string, string][] = [
        ["sessions_user", "sessions", "user_id"],
        ["invites_user", "invites", "user_id"],
        ["connections_requester", "connections", "requester_id"],
        ["connections_addressee", "connections", "addressee_id"],
        ["connections_blocked_by", "connections", "blocked_by"],
        ["threads_owner", "threads", "owner_id"],
        ["questions_thread", "questions", "thread_id"],
        ["decisions_decided_by", "decisions", "decided_by"],
        ["assets_owner", "assets", "owner_id"],
        ["assets_question", "assets", "question_id"],
      ];
      for (const [name, table, column] of indexes) {
        await db.schema.createIndex(name).on(table).column(column).execute();
      }
    },
  },
  "0005_rate_and_retention_indexes": {
    async up(db: Kysely<any>) {
      // Rate limits and duplicate merging count recent rows per user; retention finds old rows.
      const indexes: [string, string, string[]][] = [
        ["questions_asker_created", "questions", ["asker_id", "created_at"]],
        ["questions_asker_hash", "questions", ["asker_id", "card_hash"]],
        ["questions_updated", "questions", ["updated_at"]],
        ["decisions_decider_decided", "decisions", ["decided_by", "decided_at"]],
        ["assets_owner_created", "assets", ["owner_id", "created_at"]],
        ["assets_created", "assets", ["created_at"]],
        ["threads_updated", "threads", ["updated_at"]],
        ["sessions_refresh_expires", "sessions", ["refresh_expires_at"]],
        ["invites_expires", "invites", ["expires_at"]],
        ["events_created", "events", ["created_at"]],
      ];
      for (const [name, table, columns] of indexes) {
        await db.schema.createIndex(name).on(table).columns(columns).execute();
      }
      // Covered by questions_asker_created.
      await db.schema.dropIndex("questions_asker").execute();
    },
  },
  "0006_replies": {
    async up(db: Kysely<any>) {
      // Clarification requests and supplements (spec 4); they go with their question, and with
      // their author's account (spec 6.3).
      await db.schema
        .createTable("replies")
        .addColumn("id", "text", (c) => c.primaryKey())
        .addColumn("question_id", "text", (c) =>
          c.notNull().references("questions.id").onDelete("cascade"),
        )
        .addColumn("kind", "text", (c) => c.notNull())
        .addColumn("author_id", "text", (c) =>
          c.notNull().references("users.id").onDelete("cascade"),
        )
        .addColumn("body", "text", (c) => c.notNull())
        .addColumn("created_at", "text", (c) => c.notNull())
        .execute();
      await db.schema
        .createIndex("replies_question_created")
        .on("replies")
        .columns(["question_id", "created_at"])
        .execute();
      // The hourly limit counts each author's recent replies.
      await db.schema
        .createIndex("replies_author_created")
        .on("replies")
        .columns(["author_id", "created_at"])
        .execute();
    },
  },
};
