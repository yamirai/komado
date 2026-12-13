// Generated from generated/openapi.yaml by scripts/build-types.mjs. Do not edit.
export interface components {
  schemas: {
    Answer: {
      questionId: components["schemas"]["QuestionId"];
      /** For choice. */
      optionId?: string;
      /** For task. */
      done?: boolean;
      note?: string;
      via: components["schemas"]["AnswerRoute"];
    };
    AnswerFields: {
      /** For choice. */
      optionId?: string;
      /** For task. */
      done?: boolean;
      note?: string;
      via: components["schemas"]["AnswerRoute"];
    };
    AnswerRequest: {
      version: number;
      /** For choice. */
      optionId?: string;
      /** For task. */
      done?: boolean;
      note?: string;
      via: components["schemas"]["AnswerRoute"];
    };
    /** Where an answer was sent from. */
    AnswerRoute: "app" | "claude_session";
    AssetId: string;
    /** A reference to an uploaded image or HTML file (D-034). Not `oneOf`, since an image or HTML
reference also matches `UnknownAssetRef`; `kind` tells the known ones apart. */
    AssetRef: components["schemas"]["ImageAssetRef"] | components["schemas"]["HtmlAssetRef"];
    AttachedLink: {
      url: string;
      kind: components["schemas"]["LinkKind"];
      title: string;
      note?: string;
    };
    CancelRequest: {
      version: number;
    };
    /** One line of prior decisions or constraints. */
    CardLine: string;
    Connection: {
      id: components["schemas"]["ConnectionId"];
      user: components["schemas"]["UserSummary"];
      createdAt: string;
    };
    ConnectionId: string;
    /** The file to upload; the server checks its format and size before issuing the URL. */
    CreateAssetRequest: components["schemas"]["ImageAssetFields"] | components["schemas"]["HtmlAssetFields"];
    /** Connect with the token of an invite link. */
    CreateConnectionRequest: {
      inviteToken: string;
    };
    CreateQuestionRequest: {
      card: components["schemas"]["QuestionCard"];
      /** CLAUDE_CODE_SESSION_ID of the asking session. */
      sessionId?: string;
    };
    Decision: {
      id: components["schemas"]["DecisionId"];
      questionId: components["schemas"]["QuestionId"];
      /** The question card as of the decision. */
      card: components["schemas"]["QuestionCard"];
      /** For choice. */
      optionId?: string;
      /** For task. */
      done?: boolean;
      note?: string;
      via: components["schemas"]["AnswerRoute"];
      /** Absent when the decider deleted the account (D-060). */
      decidedBy?: components["schemas"]["UserSummary"];
      decidedAt: string;
    };
    DecisionId: string;
    Evidence: {
      title: string;
      body: string;
      image?: components["schemas"]["AssetRef"];
    };
    /** The user-facing ID, such as `@tanaka` (D-013, D-063). */
    Handle: string;
    HtmlAssetFields: {
      kind: "html";
      mediaType: "text/html";
      /** Bytes, up to 2 MB. */
      size: number;
      sha256: string;
    };
    HtmlAssetRef: {
      id: components["schemas"]["AssetId"];
      kind: "html";
      mediaType: "text/html";
      /** Bytes, up to 2 MB. */
      size: number;
      sha256: string;
    };
    IdTokenGrant: {
      /** A Google ID token from the sign-in flow. */
      idToken: string;
    };
    ImageAssetFields: {
      kind: "image";
      mediaType: "image/png" | "image/jpeg" | "image/webp";
      /** Bytes, up to 5 MB. */
      size: number;
      sha256: string;
    };
    ImageAssetRef: {
      id: components["schemas"]["AssetId"];
      kind: "image";
      mediaType: "image/png" | "image/jpeg" | "image/webp";
      /** Bytes, up to 5 MB. */
      size: number;
      sha256: string;
    };
    Invite: {
      token: string;
      url: string;
      expiresAt: string;
    };
    /** Where a link points; a client shows a kind it does not know as `other`. */
    LinkKind: "artifact" | "github" | "figma" | "doc" | "other";
    Me: {
      userId: components["schemas"]["UserId"];
      /** Absent until the first-time setup. */
      handle?: components["schemas"]["Handle"];
      displayName?: string;
    };
    /** RFC 9457 Problem Details with a machine-readable code. */
    Problem: {
      type: string;
      title: string;
      status: number;
      detail?: string;
      code: components["schemas"]["ProblemCode"];
    };
    /** The machine-readable error codes (D-130), with the HTTP status each comes with. Open (D-129): a
later version of v1 may add a code, and a client handles a code it does not know by the status. */
    ProblemCode: "already_decided" | "already_delivered" | "already_uploaded" | "asset_not_found" | "cancelled" | "connection_not_found" | "cursor_expired" | "domain_not_allowed" | "handle_immutable" | "handle_required" | "handle_taken" | "internal" | "invalid_answer" | "invalid_card" | "invalid_cursor" | "invalid_grant" | "invalid_json" | "invalid_limit" | "invalid_query" | "invalid_request" | "invalid_signature" | "invite_not_found" | "not_asker" | "not_connected" | "not_decided" | "not_found" | "not_recipient" | "question_not_found" | "rate_limited" | "recipient_not_connected" | "secret_detected" | "thread_not_found" | "too_large" | "unauthenticated" | "version_conflict" | "wrong_format" | "wrong_hash" | "wrong_media_type" | "wrong_size";
    Question: {
      id: components["schemas"]["QuestionId"];
      threadId: components["schemas"]["ThreadId"];
      card: components["schemas"]["QuestionCard"];
      state: components["schemas"]["QuestionState"];
      /** Incremented on every state change; sent back when answering (D-030). */
      version: number;
      asker: components["schemas"]["UserSummary"];
      /** Absent when the recipient deleted the account; shown as an invalid recipient (D-060). */
      recipient?: components["schemas"]["UserSummary"];
      /** The asking Claude Code session; visible to the asker only. */
      sessionId?: string;
      createdAt: string;
      updatedAt: string;
    };
    /** The fixed shape of a question, filled in by the asker's Claude. */
    QuestionCard: {
      kind: components["schemas"]["QuestionKind"];
      thread: components["schemas"]["ThreadRef"];
      title: string;
      /** Up to 3 sentences. */
      summary: string;
      priorDecisions?: components["schemas"]["CardLine"][];
      constraints?: components["schemas"]["CardLine"][];
      /** 2 to 4 when kind is choice; absent otherwise. */
      options?: components["schemas"]["QuestionOption"][];
      /** One-pager HTML that explains the whole question. */
      explainer?: components["schemas"]["AssetRef"];
      evidence?: components["schemas"]["Evidence"][];
      links?: components["schemas"]["AttachedLink"][];
      /** Exactly one recipient, who must be a connected user. */
      to: components["schemas"]["Handle"];
      urgency: components["schemas"]["Urgency"];
    };
    QuestionDetail: {
      question: components["schemas"]["Question"];
      thread: components["schemas"]["Thread"];
      replies: components["schemas"]["Reply"][];
      decision?: components["schemas"]["Decision"];
    };
    QuestionId: string;
    /** choice / task request to the answerer / free-form */
    QuestionKind: "choice" | "task" | "open";
    QuestionOption: {
      id: string;
      label: string;
      /** One-line pros and cons. */
      tradeoff: string;
      image?: components["schemas"]["AssetRef"];
      /** One-pager HTML for this option. */
      html?: components["schemas"]["AssetRef"];
      recommended?: boolean;
      /** One-line reason for the recommendation (D-027). */
      recommendReason?: string;
    };
    /** Question states (docs/spec.md section 4, D-026). */
    QuestionState: "open" | "clarifying" | "decided" | "delivered" | "cancelled";
    RefreshTokenGrant: {
      refreshToken: string;
    };
    Reply: {
      id: components["schemas"]["ReplyId"];
      questionId: components["schemas"]["QuestionId"];
      kind: components["schemas"]["ReplyKind"];
      author: components["schemas"]["UserSummary"];
      body: string;
      createdAt: string;
    };
    ReplyId: string;
    /** clarification request from the answerer, or supplement from the asker */
    ReplyKind: "clarification" | "supplement";
    ReplyRequest: {
      version: number;
      body: string;
    };
    /** The refresh token of the sign-in to end (D-106). */
    RevokeRequest: {
      refreshToken: string;
    };
    Thread: {
      id: components["schemas"]["ThreadId"];
      title: string;
    };
    ThreadId: string;
    ThreadRef: {
      id?: components["schemas"]["ThreadId"];
      title: string;
      /** Position within the thread, such as "Placement (2/3)". */
      step?: string;
    };
    /** Exchange a Google ID token, or a refresh token, for a komado access token (D-024). */
    TokenRequest: components["schemas"]["IdTokenGrant"] | components["schemas"]["RefreshTokenGrant"];
    TokenResponse: {
      accessToken: string;
      refreshToken: string;
      /** Seconds until the access token expires. */
      expiresIn: number;
    };
    /** Fields to change on the signed-in user. */
    UpdateMeRequest: {
      /** Accepted only while unset; the ID cannot change once set. */
      handle?: components["schemas"]["Handle"];
      displayName?: string;
    };
    Urgency: "blocking" | "soon" | "whenever";
    UserId: string;
    UserSummary: {
      userId: components["schemas"]["UserId"];
      handle: components["schemas"]["Handle"];
      displayName: string;
    };
    "V1.ConnectionChanged": {
      type: "connection";
      at: string;
      connection: components["schemas"]["Connection"];
    };
    "V1.ConnectionRemoved": {
      type: "connection_removed";
      at: string;
      connectionId: components["schemas"]["ConnectionId"];
    };
    "V1.DecisionRecorded": {
      type: "decision";
      at: string;
      decision: components["schemas"]["Decision"];
    };
    "V1.QuestionChanged": {
      type: "question";
      at: string;
      question: components["schemas"]["Question"];
    };
    /** The question, its replies and decision were deleted on the server. */
    "V1.QuestionDeleted": {
      type: "question_deleted";
      at: string;
      questionId: components["schemas"]["QuestionId"];
    };
    "V1.ReplyAdded": {
      type: "reply";
      at: string;
      reply: components["schemas"]["Reply"];
    };
    /** One change visible to the user since the previous cursor. A union with the type as its
discriminator, so generated clients decode each kind with its payload. */
    "V1.SyncEvent": components["schemas"]["V1.QuestionChanged"] | components["schemas"]["V1.ReplyAdded"] | components["schemas"]["V1.DecisionRecorded"] | components["schemas"]["V1.ConnectionChanged"] | components["schemas"]["V1.QuestionDeleted"] | components["schemas"]["V1.ConnectionRemoved"];
    /** answer, reply and cancel send back the question's version, and are rejected if it changed (D-030). */
    VersionCheck: {
      version: number;
    };
    WellKnown: {
      /** Supported API versions, newest first; the previous one stays usable (D-020). */
      apiVersions: string[];
      /** Features added to v1 after v1.0 that this server supports, such as a question kind (D-132).
A client uses an added feature only with a server that lists it; v1.0 lists none. */
      features: string[];
      oidc: {
        issuer: string;
        clientId: string;
      };
    };
  };
}
