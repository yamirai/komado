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
// Identifiers (D-063): a type prefix and a ULID.

const ulid = "[0-9A-HJKMNP-TV-Z]{26}";

@pattern("^usr_${ulid}$")
scalar UserId extends string;

@pattern("^qst_${ulid}$")
scalar QuestionId extends string;

@pattern("^thr_${ulid}$")
scalar ThreadId extends string;

@pattern("^rep_${ulid}$")
scalar ReplyId extends string;

@pattern("^dec_${ulid}$")
scalar DecisionId extends string;

@pattern("^con_${ulid}$")
scalar ConnectionId extends string;

@pattern("^ast_${ulid}$")
scalar AssetId extends string;

/** The user-facing ID, such as `@tanaka` (D-013, D-063). */
@pattern("^@[a-z0-9_]{3,30}$")
scalar Handle extends string;

// ---------------------------------------------------------------------------
// Open values (D-129). A union with a `string` member, or with a model marked
// `x-komado-unknown`, is open: a client reads values added in a later version of v1 without
// failing, and skips or shows what it does not know. The server's validators and types close
// them, so it accepts and sends only the values it knows.

// ---------------------------------------------------------------------------
// Data formats (docs/spec.md section 5)

model ImageAssetFields {
  kind: "image";
  mediaType: "image/png" | "image/jpeg" | "image/webp" | string;

  /** Bytes, up to 5 MB. */
  @minValue(1)
  @maxValue(5242880)
  size: int32;

  @pattern("^[0-9a-f]{64}$")
  sha256: string;
}

model HtmlAssetFields {
  kind: "html";
  mediaType: "text/html";

  /** Bytes, up to 2 MB. */
  @minValue(1)
  @maxValue(2097152)
  size: int32;

  @pattern("^[0-9a-f]{64}$")
  sha256: string;
}

model ImageAssetRef {
  id: AssetId;
  ...ImageAssetFields;
}

model HtmlAssetRef {
  id: AssetId;
  ...HtmlAssetFields;
}

/** A file of a kind added in a later version; a client does not show it (D-129). */
@OpenAPI.extension("x-komado-unknown", true)
@JsonSchema.extension("x-komado-unknown", true)
model UnknownAssetRef {
  id: AssetId;
  kind: string;
}

/**
 * A reference to an uploaded image or HTML file (D-034). Not `oneOf`, since an image or HTML
 * reference also matches `UnknownAssetRef`; `kind` tells the known ones apart.
 */
@jsonSchema
union AssetRef {
  ImageAssetRef,
  HtmlAssetRef,
  UnknownAssetRef,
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
  @maxLength(2048)
  url: url;
  kind: LinkKind;

  @maxLength(100)
  title: string;

  @maxLength(200)
  note?: string;
}

/** Where a link points; a client shows a kind it does not know as `other`. */
union LinkKind {
  "artifact",
  "github",
  "figma",
  "doc",
  "other",
  string,
}

/** choice / task request to the answerer / free-form */
union QuestionKind {
  "choice",
  "task",
  "open",
  string,
}

/** One line of prior decisions or constraints. */
@maxLength(200)
scalar CardLine extends string;

/** The fixed shape of a question, filled in by the asker's Claude. */
@jsonSchema
model QuestionCard {
  kind: QuestionKind;

  thread: ThreadRef;

  @maxLength(60)
  title: string;

  /** Up to 3 sentences. */
  @maxLength(300)
  summary: string;

  @maxItems(20)
  priorDecisions?: CardLine[];

  @maxItems(20)
  constraints?: CardLine[];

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
  string,
}

/** Where an answer was sent from. */
union AnswerRoute {
  /** Decided in the app */
  "app",

  /** Sent from Claude at the user's request */
  "claude_session",

  string,
}

model AnswerFields {
  /** For choice. */
  @pattern("^[A-D]$")
  optionId?: string;

  /** For task. */
  done?: boolean;

  @maxLength(1000)
  note?: string;

  via: AnswerRoute;
}

@jsonSchema
model Answer {
  questionId: QuestionId;
  ...AnswerFields;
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
  string,
}

model UserSummary {
  userId: UserId;
  handle: Handle;
  displayName: string;
}

model Question {
  id: QuestionId;
  threadId: ThreadId;
  card: QuestionCard;
  state: QuestionState;

  /** Incremented on every state change; sent back when answering (D-030). */
  version: int32;

  asker: UserSummary;

  /** Absent when the recipient deleted the account; shown as an invalid recipient (D-060). */
  recipient?: UserSummary;

  /** The asking Claude Code session; visible to the asker only. */
  sessionId?: string;

  createdAt: utcDateTime;
  updatedAt: utcDateTime;
}

/** clarification request from the answerer, or supplement from the asker */
union ReplyKind {
  "clarification",
  "supplement",
  string,
}

model Reply {
  id: ReplyId;
  questionId: QuestionId;

  kind: ReplyKind;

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

  ...AnswerFields;

  /** Absent when the decider deleted the account (D-060). */
  decidedBy?: UserSummary;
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

model Connection {
  id: ConnectionId;
  user: UserSummary;
  createdAt: utcDateTime;
}

model Invite {
  token: string;
  url: url;
  expiresAt: utcDateTime;
}

model Me {
  userId: UserId;

  /** Absent until the first-time setup. */
  handle?: Handle;

  displayName?: string;
}

// ---------------------------------------------------------------------------
// Errors (D-035)

/**
 * The machine-readable error codes (D-130), with the HTTP status each comes with. Open (D-129): a
 * later version of v1 may add a code, and a client handles a code it does not know by the status.
 */
union ProblemCode {
  /** 409: the question has already been decided; `detail` names who decided it */
  "already_decided",

  /** 409: the decision has already reached the asking session */
  "already_delivered",

  /** 409: the file of this asset is already uploaded */
  "already_uploaded",

  /** 404: no such asset, or not one the user may read */
  "asset_not_found",

  /** 409: the asker has cancelled the question */
  "cancelled",

  /** 404: no such connection of the user */
  "connection_not_found",

  /** 410: events after the `/sync` cursor may have been deleted; sync again without a cursor (D-133) */
  "cursor_expired",

  /** 403: the account's email domain may not sign in to this server (D-080) */
  "domain_not_allowed",

  /** 409: the user's ID is set and cannot change */
  "handle_immutable",

  /** 409: the user must set an ID first */
  "handle_required",

  /** 409: another user has this ID */
  "handle_taken",

  /** 500: the server failed */
  "internal",

  /** 422: the answer does not fit the question's kind or options */
  "invalid_answer",

  /** 422: the card breaks a rule across its fields (spec 5) */
  "invalid_card",

  /** 422: the `/sync` cursor is not one the server gave; sync again without a cursor */
  "invalid_cursor",

  /** 401: the ID token or refresh token is not valid */
  "invalid_grant",

  /** 400: the request body is not JSON */
  "invalid_json",

  /** 400: `limit` is not a whole number from 1 to 100 */
  "invalid_limit",

  /** 400: `q` is longer than 200 characters */
  "invalid_query",

  /** 422: the request body does not match its schema, including a value this server does not know (D-129) */
  "invalid_request",

  /** 403: the signed URL is not valid or has expired */
  "invalid_signature",

  /** 404: the invite is unknown, used, expired or the user's own */
  "invite_not_found",

  /** 403: only the asker can do this */
  "not_asker",

  /** 422: the parties of the question are no longer connected */
  "not_connected",

  /** 409: the question has not been decided yet */
  "not_decided",

  /** 404: no such endpoint */
  "not_found",

  /** 403: only the recipient can do this */
  "not_recipient",

  /** 404: no such question, or not one the user is a party to */
  "question_not_found",

  /** 429: a send-rate limit was reached; `Retry-After` says when to try again */
  "rate_limited",

  /** 422: the card's recipient is not connected with the asker */
  "recipient_not_connected",

  /** 422: the card or file looks like it contains a secret (spec 6.7) */
  "secret_detected",

  /** 404: the card's thread is not one of the asker's */
  "thread_not_found",

  /** 413: the uploaded file is larger than declared */
  "too_large",

  /** 401: no valid access token */
  "unauthenticated",

  /** 409: the question changed since the version sent; reload it and try again */
  "version_conflict",

  /** 422: the uploaded file is not of its declared format */
  "wrong_format",

  /** 422: the uploaded file does not match its declared hash */
  "wrong_hash",

  /** 422: the upload's Content-Type is not the declared one */
  "wrong_media_type",

  /** 422: the uploaded file's size is not the declared one */
  "wrong_size",

  string,
}

/** RFC 9457 Problem Details with a machine-readable code. */
model Problem {
  type: string;
  title: string;
  status: int32;
  detail?: string;
  code: ProblemCode;
}

@error
model ProblemResponse {
  @statusCode _: 400 | 401 | 403 | 404 | 409 | 410 | 413 | 422 | 429 | 500;
  @header contentType: "application/problem+json";
  @body problem: Problem;
}

// ---------------------------------------------------------------------------
// Discovery and sign-in (unversioned or before sign-in)

model WellKnown {
  /** Supported API versions, newest first; the previous one stays usable (D-020). */
  apiVersions: string[];

  /**
   * Features added to v1 after v1.0 that this server supports, such as a question kind (D-132).
   * A client uses an added feature only with a server that lists it; v1.0 lists none.
   */
  features: string[];

  oidc: {
    issuer: url;
    clientId: string;
  };
}

@route("/.well-known/komado")
@get
@useAuth(NoAuth)
op getWellKnown(): WellKnown | ProblemResponse;

model TokenResponse {
  accessToken: string;
  refreshToken: string;

  /** Seconds until the access token expires. */
  expiresIn: int32;
}

// ---------------------------------------------------------------------------
// Request bodies. Each is emitted as JSON Schema so the server validates it with Ajv (D-128).

model IdTokenGrant {
  /** A Google ID token from the sign-in flow. */
  @maxLength(8192)
  idToken: string;
}

model RefreshTokenGrant {
  @maxLength(256)
  refreshToken: string;
}

/** The refresh token of the sign-in to end (D-106). */
@jsonSchema
model RevokeRequest {
  @maxLength(256)
  refreshToken: string;
}

/** Exchange a Google ID token, or a refresh token, for a komado access token (D-024). */
@jsonSchema
@oneOf
union TokenRequest {
  IdTokenGrant,
  RefreshTokenGrant,
}

/** Fields to change on the signed-in user. */
@jsonSchema
model UpdateMeRequest {
  /** Accepted only while unset; the ID cannot change once set. */
  handle?: Handle;

  @minLength(1)
  @maxLength(50)
  displayName?: string;
}

/** Connect with the token of an invite link. */
@jsonSchema
model CreateConnectionRequest {
  @maxLength(256)
  inviteToken: string;
}

@jsonSchema
model CreateQuestionRequest {
  card: QuestionCard;

  /** CLAUDE_CODE_SESSION_ID of the asking session. */
  @maxLength(128)
  sessionId?: string;
}

/** answer, reply and cancel send back the question's version, and are rejected if it changed (D-030). */
model VersionCheck {
  @minValue(1)
  version: int32;
}

@jsonSchema
model AnswerRequest {
  ...VersionCheck;
  ...AnswerFields;
}

@jsonSchema
model ReplyRequest {
  ...VersionCheck;

  @maxLength(2000)
  body: string;
}

@jsonSchema
model CancelRequest {
  ...VersionCheck;
}

/** The file to upload; the server checks its format and size before issuing the URL. */
@jsonSchema
@oneOf
union CreateAssetRequest {
  ImageAssetFields,
  HtmlAssetFields,
}

// ---------------------------------------------------------------------------
// Version 1 (D-054)

@route("/v1")
namespace V1 {
  @route("/auth/token")
  @post
  @useAuth(NoAuth)
  op exchangeToken(@body body: TokenRequest): TokenResponse | ProblemResponse;

  /**
   * Ends the sign-in holding this refresh token, so neither of its tokens works any more. Answers
   * 204 whether or not the token was live, as RFC 7009 does (D-106).
   */
  @route("/auth/revoke")
  @post
  @useAuth(NoAuth)
  op revokeToken(@body body: RevokeRequest): NoContentResponse | ProblemResponse;

  @route("/me")
  interface MeOps {
    @get get(): Me | ProblemResponse;

    /** First-time ID and display name. */
    @patch update(@body body: UpdateMeRequest): Me | ProblemResponse;

    /** Deletes the account, its connections and the posts it sent. */
    @delete delete(): NoContentResponse | ProblemResponse;
  }

  @route("/invites")
  @post
  op createInvite(): (CreatedResponse & Body<Invite>) | ProblemResponse;

  /** Deletes every unused invite the user created, so a shared link stops working (D-107). */
  @route("/invites")
  @delete
  op revokeInvites(): NoContentResponse | ProblemResponse;

  /**
   * Who made an unused, unexpired invite, so the reader can see it before connecting; does not
   * use the invite. Unknown, used or expired invites and one's own give 404 `invite_not_found`
   * (D-125).
   */
  @route("/invites/{token}")
  @get
  op getInvite(@path @maxLength(256) token: string): {
    inviter: UserSummary;
  } | ProblemResponse;

  @route("/connections")
  interface Connections {
    /**
     * Every connection the user can see, oldest first. The app reads it when it syncs without a
     * cursor, since /sync keeps events only for the retention period (spec 6.4).
     */
    @get list(): {
      connections: Connection[];
    } | ProblemResponse;

    /** Connect with the token of an invite link. */
    @post create(@body body: CreateConnectionRequest): (CreatedResponse & Body<Connection>) | ProblemResponse;

    @route("/{id}") @delete remove(@path id: ConnectionId): NoContentResponse | ProblemResponse;
  }

  @route("/questions")
  interface Questions {
    @post create(@body body: CreateQuestionRequest): (CreatedResponse & Body<Question>) | ProblemResponse;

    /** One question with its thread. Parties only. */
    @route("/{id}") @get get(@path id: QuestionId): QuestionDetail | ProblemResponse;

    /** Answer and record the decision; rejected unless version matches. */
    @route("/{id}/answer")
    @post
    answer(@path id: QuestionId, @body body: AnswerRequest): Decision | ProblemResponse;

    @route("/{id}/replies")
    @post
    reply(@path id: QuestionId, @body body: ReplyRequest): (CreatedResponse & Body<Reply>) | ProblemResponse;

    @route("/{id}/cancel")
    @post
    cancel(@path id: QuestionId, @body body: CancelRequest): Question | ProblemResponse;

    /** Record that the decision reached the asking session. */
    @route("/{id}/delivered") @post delivered(@path id: QuestionId): Question | ProblemResponse;
  }

  /** Past decisions the user is a party to; partial match on title and thread name. */
  @route("/decisions")
  @get
  op searchDecisions(
    @query q?: string,
    @query @minValue(1) @maxValue(100) limit?: int32 = 50,
  ): {
    decisions: Decision[];
  } | ProblemResponse;

  @route("/assets")
  interface Assets {
    /** Issue a signed URL for uploading an image or HTML. */
    @post create(@body body: CreateAssetRequest): (CreatedResponse & Body<{
      asset: AssetRef;
      uploadUrl: url;
      expiresAt: utcDateTime;
    }>) | ProblemResponse;

    /** Signed download URL; parties only. */
    @route("/{id}") @get get(@path id: AssetId): {
      asset: AssetRef;
      downloadUrl: url;
      expiresAt: utcDateTime;
    } | ProblemResponse;

    /** Upload the file's bytes to the URL returned by create; the signature in the URL authorizes it (D-065). */
    @route("/{id}/content")
    @put
    @useAuth(NoAuth)
    upload(
      @path id: AssetId,
      @query expires: int64,
      @query sig: string,
      @header contentType: "image/png" | "image/jpeg" | "image/webp" | "text/html",
      @body body: bytes,
    ): NoContentResponse | ProblemResponse;

    /** Download the file from the URL returned by get; HTML comes as a sandboxed attachment (D-065). */
    @route("/{id}/content")
    @get
    @useAuth(NoAuth)
    download(@path id: AssetId, @query expires: int64, @query sig: string): {
      @header contentType: "image/png" | "image/jpeg" | "image/webp" | "text/html";
      @body body: bytes;
    } | ProblemResponse;
  }

  model QuestionChanged {
    type: "question";
    at: utcDateTime;
    question: Question;
  }

  model ReplyAdded {
    type: "reply";
    at: utcDateTime;
    reply: Reply;
  }

  model DecisionRecorded {
    type: "decision";
    at: utcDateTime;
    decision: Decision;
  }

  model ConnectionChanged {
    type: "connection";
    at: utcDateTime;
    connection: Connection;
  }

  /** The question, its replies and decision were deleted on the server. */
  model QuestionDeleted {
    type: "question_deleted";
    at: utcDateTime;
    questionId: QuestionId;
  }

  model ConnectionRemoved {
    type: "connection_removed";
    at: utcDateTime;
    connectionId: ConnectionId;
  }

  /** A change of a kind added in a later version; a client skips it (D-129). */
  @OpenAPI.extension("x-komado-unknown", true)
  model UnknownSyncEvent {
    type: string;
    at: utcDateTime;
  }

  /**
   * One change visible to the user since the previous cursor. A union with the type as its
   * discriminator, so generated clients decode each kind with its payload.
   */
  @discriminated(#{ discriminatorPropertyName: "type", envelope: "none" })
  union SyncEvent {
    question: QuestionChanged,
    reply: ReplyAdded,
    decision: DecisionRecorded,
    connection: ConnectionChanged,
    question_deleted: QuestionDeleted,
    connection_removed: ConnectionRemoved,
  }

  /**
   * Every change since the cursor. A cursor older than the server's retention period is refused
   * with 410 `cursor_expired`, since events after it may have been deleted; the client then clears
   * what it keeps and syncs again without a cursor (D-133).
   */
  @route("/sync")
  @get
  op sync(@query cursor?: string): {
    events: (SyncEvent | UnknownSyncEvent)[];

    /** Pass back as cursor on the next call. */
    cursor: string;

    /** True when more events are waiting; call again right away. */
    hasMore: boolean;
  } | ProblemResponse;
}
