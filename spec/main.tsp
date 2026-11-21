// SPDX-License-Identifier: Apache-2.0
// The komado API contract (docs/spec.md sections 4 to 6). The emitted OpenAPI and
// JSON Schema under generated/ are committed; regenerate them with `pnpm --dir spec build`.
import "@typespec/http";
import "@typespec/openapi";
import "@typespec/json-schema";

using Http;
using OpenAPI;
using TypeSpec.JsonSchema;

@service(#{ title: "komado" })
@info(#{ version: "1" })
@useAuth(BearerAuth)
namespace Komado;

// ---------------------------------------------------------------------------
// Identifiers (D-053): a type prefix and a ULID.

@pattern("^usr_[0-9A-HJKMNP-TV-Z]{26}$")
scalar UserId extends string;

@pattern("^qst_[0-9A-HJKMNP-TV-Z]{26}$")
scalar QuestionId extends string;

@pattern("^thr_[0-9A-HJKMNP-TV-Z]{26}$")
scalar ThreadId extends string;

@pattern("^rep_[0-9A-HJKMNP-TV-Z]{26}$")
scalar ReplyId extends string;

@pattern("^dec_[0-9A-HJKMNP-TV-Z]{26}$")
scalar DecisionId extends string;

@pattern("^con_[0-9A-HJKMNP-TV-Z]{26}$")
scalar ConnectionId extends string;

@pattern("^ast_[0-9A-HJKMNP-TV-Z]{26}$")
scalar AssetId extends string;

/** The user-facing ID, such as `@tanaka` (D-013, D-053). */
@pattern("^@[a-z0-9_]{3,30}$")
scalar Handle extends string;

// ---------------------------------------------------------------------------
// Data formats (docs/spec.md section 5)

/** A reference to an uploaded image or HTML file (D-034). */
@jsonSchema
model AssetRef {
  id: AssetId;
  kind: "image" | "html";
  mediaType: "image/png" | "image/jpeg" | "image/webp" | "text/html";

  /** Bytes. Images up to 5 MB, HTML up to 2 MB; the server enforces the limit per kind. */
  @minValue(1)
  @maxValue(5242880)
  size: int32;

  @pattern("^[0-9a-f]{64}$")
  sha256: string;
}

model ThreadRef {
  id?: ThreadId;

  @maxLength(60)
  title: string;

  /** Position within the thread, such as "Placement (2/3)". */
  @maxLength(30)
  step?: string;
}

model QuestionOption {
  @pattern("^[A-D]$")
  id: string;

  @maxLength(60)
  label: string;

  /** One-line pros and cons. */
  @maxLength(120)
  tradeoff: string;

  image?: AssetRef;

  /** One-pager HTML for this option. */
  html?: AssetRef;

  recommended?: boolean;

  /** One-line reason for the recommendation (D-027). */
  @maxLength(120)
  recommendReason?: string;
}

model Evidence {
  @maxLength(60)
  title: string;

  @maxLength(1000)
  body: string;

  image?: AssetRef;
}

model AttachedLink {
  url: url;
  kind: "artifact" | "github" | "figma" | "doc" | "other";

  @maxLength(100)
  title: string;

  @maxLength(200)
  note?: string;
}

/** The fixed shape of a question, filled in by the asker's Claude. */
@jsonSchema
model QuestionCard {
  /** choice / task request to the answerer / free-form */
  kind: "choice" | "task" | "open";

  thread: ThreadRef;

  @maxLength(60)
  title: string;

  /** Up to 3 sentences. */
  @maxLength(300)
  summary: string;

  @maxItems(20)
  priorDecisions?: string[];

  @maxItems(20)
  constraints?: string[];

  /** 2 to 4 when kind is choice; absent otherwise. */
  @minItems(2)
  @maxItems(4)
  options?: QuestionOption[];

  /** One-pager HTML that explains the whole question. */
  explainer?: AssetRef;

  @maxItems(10)
  evidence?: Evidence[];

  @maxItems(10)
  links?: AttachedLink[];

  /** Exactly one recipient, who must be a connected user. */
  to: Handle;

  urgency: Urgency;
}

union Urgency {
  "blocking",
  "soon",
  "whenever",
}

/** Where an answer was sent from. */
union AnswerRoute {
  /** Decided in the app */
  "app",

  /** Sent directly from Claude */
  "claude_session",

  /** Claude's draft confirmed in the app */
  "claude_draft",
}

@jsonSchema
model Answer {
  questionId: QuestionId;

  /** For choice. */
  @pattern("^[A-D]$")
  optionId?: string;

  /** For task. */
  done?: boolean;

  @maxLength(1000)
  note?: string;

  via: AnswerRoute;
}

// ---------------------------------------------------------------------------
// Resources

/** Question states (docs/spec.md section 4, D-026). */
union QuestionState {
  "open",
  "clarifying",
  "decided",
  "delivered",
  "cancelled",
}

model UserSummary {
  userId: UserId;
  handle: Handle;
  displayName: string;
  away: boolean;
}

model Question {
  id: QuestionId;
  threadId: ThreadId;
  card: QuestionCard;
  state: QuestionState;

  /** Incremented on every state change; sent back when answering (D-030). */
  version: int32;

  asker: UserSummary;
  recipient: UserSummary;

  /** People the question was forwarded through, oldest first. */
  forwardedFrom: UserSummary[];

  /** The asking Claude Code session; visible to the asker only. */
  sessionId?: string;

  createdAt: utcDateTime;
  updatedAt: utcDateTime;
}

model Reply {
  id: ReplyId;
  questionId: QuestionId;

  /** clarification request from the answerer, or supplement from the asker */
  kind: "clarification" | "supplement";

  author: UserSummary;

  @maxLength(2000)
  body: string;

  createdAt: utcDateTime;
}

model Decision {
  id: DecisionId;
  questionId: QuestionId;

  /** The question card as of the decision. */
  card: QuestionCard;

  optionId?: string;
  done?: boolean;
  note?: string;
  via: AnswerRoute;
  decidedBy: UserSummary;
  decidedAt: utcDateTime;
}

model Thread {
  id: ThreadId;
  title: string;
}

model QuestionDetail {
  question: Question;
  thread: Thread;
  replies: Reply[];
  decision?: Decision;
}

union ConnectionState {
  /** A connection request this user sent */
  "requested",

  /** A connection request this user received */
  "incoming",

  "connected",

  /** Blocked by this user */
  "blocked",
}

model Connection {
  id: ConnectionId;
  user: UserSummary;
  state: ConnectionState;
  createdAt: utcDateTime;
}

model Me {
  userId: UserId;

  /** Absent until the first-time setup. */
  handle?: Handle;

  displayName?: string;
  away: boolean;

  /** Whether other users can find this user by ID. */
  discoverable: boolean;
}

// ---------------------------------------------------------------------------
// Errors (D-035)

/** RFC 9457 Problem Details with a machine-readable code. */
model Problem {
  type: string;
  title: string;
  status: int32;
  detail?: string;

  /** Stable machine-readable error code, such as `not_connected`. */
  code: string;
}

@error
model ProblemResponse {
  @statusCode _: 400 | 401 | 403 | 404 | 409 | 413 | 422 | 429 | 500;
  @header contentType: "application/problem+json";
  @body problem: Problem;
}

model NoContent {
  @statusCode _: 204;
}

// ---------------------------------------------------------------------------
// Discovery and sign-in (unversioned or before sign-in)

model WellKnown {
  /** Supported API versions, newest first; the previous one stays usable (D-020). */
  apiVersions: string[];

  oidc: {
    issuer: url;
    clientId: string;
  };
}

@route("/.well-known/komado")
@get
@useAuth(NoAuth)
op getWellKnown(): WellKnown | ProblemResponse;

/** Exchange a Google ID token, or a refresh token, for a komado access token (D-024). */
model TokenRequest {
  idToken?: string;
  refreshToken?: string;
}

model TokenResponse {
  accessToken: string;
  refreshToken: string;

  /** Seconds until the access token expires. */
  expiresIn: int32;
}

// ---------------------------------------------------------------------------
// Version 1 (D-054)

@route("/v1")
namespace V1 {
  @route("/auth/token")
  @post
  @useAuth(NoAuth)
  op exchangeToken(@body body: TokenRequest): TokenResponse | ProblemResponse;

  @route("/me")
  interface MeOps {
    @get get(): Me | ProblemResponse;

    /** First-time ID and display name, away, findable by ID. The ID cannot change once set. */
    @patch
    update(
      @body body: {
        handle?: Handle;
        displayName?: string;
        away?: boolean;
        discoverable?: boolean;
      },
    ): Me | ProblemResponse;

    /** Deletes the account, its connections and the posts it sent. */
    @delete delete(): NoContent | ProblemResponse;
  }

  /** Users who turned off findability are not returned. */
  @route("/users/{handle}")
  @get
  op getUser(@path handle: Handle): UserSummary | ProblemResponse;

  @route("/invites")
  @post
  op createInvite(): {
    @statusCode _: 201;
    @body body: {
      token: string;
      url: url;
      expiresAt: utcDateTime;
    };
  } | ProblemResponse;

  @route("/connections")
  interface Connections {
    /** Connect with an invite token, or send a connection request by ID. */
    @post create(@body body: {
      inviteToken?: string;
      handle?: Handle;
    }): {
      @statusCode _: 201;
      @body connection: Connection;
    } | ProblemResponse;

    @route("/{id}/accept") @post accept(@path id: ConnectionId): Connection | ProblemResponse;

    /** Remove a connection; with block=true, also block the user. */
    @route("/{id}") @delete remove(@path id: ConnectionId, @query block?: boolean): NoContent | ProblemResponse;
  }

  @route("/questions")
  interface Questions {
    @post create(@body body: {
      card: QuestionCard;

      /** CLAUDE_CODE_SESSION_ID of the asking session. */
      sessionId?: string;
    }): {
      @statusCode _: 201;
      @body question: Question;
    } | ProblemResponse;

    /** One question with its thread. Parties only. */
    @route("/{id}") @get get(@path id: QuestionId): QuestionDetail | ProblemResponse;

    /** Answer and record the decision; rejected unless version matches. */
    @route("/{id}/answer")
    @post
    answer(
      @path id: QuestionId,
      @body body: {
        version: int32;

        @pattern("^[A-D]$")
        optionId?: string;

        done?: boolean;

        @maxLength(1000)
        note?: string;

        via: AnswerRoute;
      },
    ): Decision | ProblemResponse;

    @route("/{id}/replies")
    @post
    reply(
      @path id: QuestionId,
      @body body: {
        version: int32;

        @maxLength(2000)
        body: string;
      },
    ): {
      @statusCode _: 201;
      @body reply: Reply;
    } | ProblemResponse;

    @route("/{id}/forward")
    @post
    forward(@path id: QuestionId, @body body: {
      version: int32;
      to: Handle;
    }): Question | ProblemResponse;

    @route("/{id}/cancel")
    @post
    cancel(@path id: QuestionId, @body body: {
      version: int32;
    }): Question | ProblemResponse;

    /** Record that the decision reached the asking session. */
    @route("/{id}/delivered") @post delivered(@path id: QuestionId): Question | ProblemResponse;
  }

  /** Past decisions the user is a party to; partial match on title and thread name. */
  @route("/decisions")
  @get
  op searchDecisions(@query q?: string, @query limit?: int32 = 50): {
    decisions: Decision[];
  } | ProblemResponse;

  @route("/assets")
  interface Assets {
    /** Issue a signed URL for uploading an image or HTML. */
    @post create(@body body: {
      kind: "image" | "html";
      mediaType: "image/png" | "image/jpeg" | "image/webp" | "text/html";
      size: int32;

      @pattern("^[0-9a-f]{64}$")
      sha256: string;
    }): {
      @statusCode _: 201;
      @body body: {
        asset: AssetRef;
        uploadUrl: url;
        expiresAt: utcDateTime;
      };
    } | ProblemResponse;

    /** Signed download URL; parties only. */
    @route("/{id}") @get get(@path id: AssetId): {
      asset: AssetRef;
      downloadUrl: url;
      expiresAt: utcDateTime;
    } | ProblemResponse;
  }

  /** One change visible to the user since the previous cursor. */
  @discriminator("type")
  model SyncEvent {
    type: string;
    at: utcDateTime;
  }

  model QuestionChanged extends SyncEvent {
    type: "question";
    question: Question;
  }

  model ReplyAdded extends SyncEvent {
    type: "reply";
    reply: Reply;
  }

  model DecisionRecorded extends SyncEvent {
    type: "decision";
    decision: Decision;
  }

  model ConnectionChanged extends SyncEvent {
    type: "connection";
    connection: Connection;
  }

  /** The question, its replies and decision were deleted on the server. */
  model QuestionDeleted extends SyncEvent {
    type: "question_deleted";
    questionId: QuestionId;
  }

  model ConnectionRemoved extends SyncEvent {
    type: "connection_removed";
    connectionId: ConnectionId;
  }

  @route("/sync")
  @get
  op sync(@query cursor?: string): {
    events: SyncEvent[];

    /** Pass back as cursor on the next call. */
    cursor: string;

    /** True when more events are waiting; call again right away. */
    hasMore: boolean;
  } | ProblemResponse;
}
