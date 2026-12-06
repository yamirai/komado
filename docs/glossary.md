# Glossary

> **Rules** (read before editing)
> - Each category is a `## <category>` section that holds one table. One term per row
> - The columns are fixed: `| Term | Definition | Code | Avoid | Former name |`. Don't add or remove columns. Write `-` in an empty cell
>   - Code: the name in code (type, table, file, key and so on)
>   - Avoid: paraphrases that must not be used. Always fill it for terms whose wording tends to drift. Separate several with commas
>   - Former name: the name before a rename, kept so that old commits and code stay searchable
> - **Don't align columns with spaces.** Write cells tightly as `| a | b |` (alignment turns a one-row addition into a whole-table diff)
> - Don't write `|` inside a cell. Rephrase instead
> - A definition is one sentence. State the condition that tells the term apart from others
> - Put each term in one category only. When it spans several, put it in the central one
> - Don't rename categories. Sort rows alphabetically within a category, ignoring case, and insert new rows at their sorted position
> - Before naming a new concept, check here. Use the existing term if there is one; otherwise add it **before** using it
> - Don't create two terms for the same thing. When a similar term exists, revise its definition instead of adding a row
> - Definitions may change and terms may be renamed (unlike decisions.md, this file always shows the current state). However:
>   - Give the reason in the commit message. A rename that reaches a public API or the data model also needs a line in decisions.md and a `Decision:` trailer
>   - After a rename, keep the old name in Former name and replace it in code and ledgers in the same commit
> - Don't write background, history or usage examples. Put them in commit messages
>
> Example:
> ```
> ## Domain
>
> | Term | Definition | Code | Avoid | Former name |
> |---|---|---|---|---|
> | workspace | The organization that is the unit of billing and member management | `Workspace` | team, tenant | project |
>
> ## Development process
>
> | Term | Definition | Code | Avoid | Former name |
> |---|---|---|---|---|
> | Epic | A group of tasks that achieves one goal, one section of backlog.md | - | theme, phase | - |
> ```
>
> **Split signals** (if any applies, split into `docs/glossary/` with one file per category; the procedure is in AGENTS.md):
> more than 300 terms / more than 350 lines excluding the rules / a category with more than 80 terms

---

## People and roles

| Term | Definition | Code | Avoid | Former name |
|---|---|---|---|---|
| Answerer | The person who reads a question and makes the decision, mainly a PdM or a designer. | `answerer` | - | - |
| Asker | The side that asks for a decision, mainly an engineer and their Claude Code session. | `asker` | - | - |
| Operator | The party that runs komado.dev, which is yamirai (a trade name). | - | - | - |
| Party | A person who may read a question and its decision: its asker, its recipient, or someone it was forwarded to. | - | - | - |
| Recipient | The one person a question is sent to, who must be a connected user. | `to` | - | - |
| User | A person who signs in to komado and can be an asker for one question and an answerer for another. | `user` | member | - |

## Accounts and connections

| Term | Definition | Code | Avoid | Former name |
|---|---|---|---|---|
| Away | The state in which a user's notifications stop and askers are told the user is away. | - | - | - |
| Block | Refusing questions, answers and connection requests from a user, enforced by the server. | - | - | - |
| Connection | The server-managed state in which two users can exchange questions and answers. | `connection` | workspace | - |
| Connection request | A request to connect sent to a user found by ID, which takes effect when that user accepts it. | - | - | - |
| Display name | The name shown on screen for a user. | `display_name` | - | - |
| Favorite | A user pinned in the app, kept only on the local Mac. | - | - | - |
| ID | The user-facing name such as `@tanaka`, unique within a server, unchangeable, and used to address and find users. | `handle` | handle (in UI and prose) | - |
| Invite token | An expiring string carried by a QR code or an invite link that connects the two users as soon as it is read. | `invite` | - | - |
| User ID | The internal ID of a user, used to record decisions. | `user_id` (`usr_…`) | member ID | - |

## Questions and answers

| Term | Definition | Code | Avoid | Former name |
|---|---|---|---|---|
| Answer | What the answerer sends, such as the chosen option and a note. | `Answer` | - | - |
| Answer route | Where an answer was sent from: `app`, `claude_session` or `claude_draft`. | `via` | - | - |
| Attached link | A URL such as an Artifact, a GitHub page or a Figma file, which komado never fetches. | `links` | - | - |
| Cancel | The asker withdrawing a question. | `cancel` | - | - |
| Clarification request | A question the answerer sends back to the asker when the material is not enough to decide. | `reply` | - | - |
| Constraints | The premises of a decision. | `constraints` | - | - |
| Evidence | Supporting material listed under the question in the main window, such as examples from other apps. | `evidence` | - | - |
| Forward | The answerer passing a question to another user they are connected to. | `forward` | - | - |
| Kind | The type of a question: `choice`, `task` or `open`. | `kind` | - | - |
| Note | A remark or condition added to an answer. | `note` | - | - |
| One-pager HTML | A single-file HTML page made by the asker's Claude and opened in a disposable WebView inside the app. | `html` / `explainer` | - | - |
| Options | The 2 to 4 candidates of a choice question. | `options` | - | - |
| Prior decisions | Decisions already made in the same thread. | `priorDecisions` | - | - |
| Progress | The position of a question within its thread, such as "Placement (2/3)". | `thread.step` | - | - |
| Question | One exchange that asks for a decision. | `question` | - | - |
| Question card | The fixed shape of a question, filled in by the asker's Claude and rendered by the app. | `QuestionCard` | - | - |
| Recommended | The option the asker's Claude recommends, with a one-line reason. | `recommended` | - | - |
| Resend | The asker sending a new question with a changed recipient or content, which is also how a decision is changed. | - | - | - |
| Sample | An image or HTML file for checking options visually. | `image` / `html` | - | - |
| Supplement | The explanation the asker adds in response to a clarification request. | `reply` | - | - |
| Task request | A question that asks the answerer to do something, such as checking the display on their iPhone. | `kind: 'task'` | - | - |
| Thread | A group of related questions, such as "the save button on the book registration screen". | `thread` | - | - |
| Tradeoff | The one-line pros and cons of an option. | `tradeoff` | - | - |
| Urgency | How urgent a question is: `blocking` (work has stopped), `soon` or `whenever`. | `urgency` | - | - |

## States

| Term | Definition | Code | Avoid | Former name |
|---|---|---|---|---|
| Awaiting answer | The question is waiting for the recipient's answer. | `open` | - | - |
| Cancelled | The asker has withdrawn the question. | `cancelled` | - | - |
| Clarifying | The answerer has asked for clarification and is waiting for the asker's supplement, shown in Sent as "Supplement needed". | `clarifying` | Clarification requested | - |
| Decided | An answer has been recorded, and the question never goes back to an earlier state. | `decided` | - | - |
| Delivered to Claude | The decision has been passed to the asking session. | `delivered` | Delivered to the session | Delivered |
| Handed off | An answer or clarification request has been passed to the asking session. | - | - | - |
| Invalid recipient | A label, not a state, shown when the recipient's account is deleted. | - | - | - |

## Decisions

| Term | Definition | Code | Avoid | Former name |
|---|---|---|---|---|
| Decision | The result the answerer chose, as recorded. | `decision` | - | - |
| Decision log | The record of decisions, each stored with the question card as of the decision and never rewritten except as account deletion and the retention period require (D-089). | `decisions` | - | - |
| Direct send | Sending an answer from the consult session's Claude after the user's permission. | `via: 'claude_session'` | - | - |
| Draft | An answer made by the consult session's Claude and confirmed by the user in the app, kept only on that Mac. | `draft: true` / `via: 'claude_draft'` | - | - |
| Undo window | The 10 seconds between deciding and sending to the server, during which the app lets the user cancel. | - | - | - |

## App screens

| Term | Definition | Code | Avoid | Former name |
|---|---|---|---|---|
| Decision bar | The strip fixed at the bottom of the center pane for deciding, asking for clarification and forwarding. | - | - | - |
| Decision log | The box of past decisions, searchable by title or thread name. | - | Decisions box | Decisions box |
| For you | The box of unanswered questions addressed to the user. | - | To you | To you |
| Integration settings | The Claude Code tab of the Settings window, which turns the komado plugin and the CLAUDE.md guidance on and off and opens the consult session. | - | - | - |
| komado app | The Mac app that stays in the menu bar and shows in the Dock while one of its windows is open. | - | - | - |
| Main window | The window for reading questions and deciding, with the For you, Sent, Decision log and Sessions boxes. | - | Inbox | Inbox |
| Menu bar popover | The panel the menu bar icon opens, which lists the questions for the user and decides them. | - | - | - |
| Option card | A card that lays options side by side for comparison. | - | - | - |
| Preview | The pane at the right of the main window that shows the explainer page or an option's HTML sample while one is open. | - | Right panel | Right panel |
| See the sample | Opening an option's HTML sample in the preview. | - | Try it out | Try it out |
| Sent | The box of questions the user has sent. | - | From you | From you |
| Session view | The feature that opens a Claude Code session in a terminal inside the app. | - | - | - |
| Sessions box | The box of the main window that lists Claude Code sessions and their state. | - | - | - |
| Settings window | The window opened with ⌘, that holds the General, Account, Connections, Claude Code and Advanced tabs. | - | - | - |

## Claude Code integration

| Term | Definition | Code | Avoid | Former name |
|---|---|---|---|---|
| Ask rule | A setting that shows the confirmation screen every time a given tool runs, applied to `komado_answer` and `komado_reply`. | `permissions.ask` | - | - |
| Asking session | The Claude Code session that sent a question, to which its answer is returned. | `session_id` | - | - |
| Background session | A Claude Code session that keeps running after its terminal closes and is opened with `claude attach`. | `claude --bg` | - | - |
| Confirmation screen | The screen where Claude Code asks for the user's permission before running a tool. | - | - | - |
| Consult session | The background Claude Code session running in `~/.komado` that watches the questions for the user and that the answerer consults before deciding. | `komado` (session name), `ConsultSession` | Side window | Side window |
| Hooks | The Claude Code mechanism that runs at fixed points, used to pass received answers to a session. | `Stop`, `UserPromptSubmit` | - | - |
| komado plugin | The Claude Code plugin bundled with the app that holds the komado skill, the MCP server and the hooks, installed from the marketplace folder inside the app. | `komado@komado`, `ClaudeIntegration.plugin` | - | - |
| komado skill | Instructions that teach Claude what to ask and how. | `app/resources/ClaudePlugins/plugins/komado/skills/komado/` | - | - |
| komado-mcp | The stdio MCP server bundled with the app that connects Claude Code and the app. | `komado-mcp` | - | - |
| loop.md | The instructions the consult session repeats with `/loop`. | `~/.komado/.claude/loop.md` | HEARTBEAT.md | - |
| Marker | The comment that marks the range the app wrote, used to undo it. | `<!-- komado:begin -->` | - | - |
| MCP tools | The seven tools `komado_search`, `komado_ask`, `komado_status`, `komado_cancel`, `komado_inbox`, `komado_answer` and `komado_reply`. | `komado_*` | - | - |
| Session | One Claude Code conversation, whose ID is recorded on each question it sends. | - | - | - |
| Turn end | The point at which Claude is about to finish its work, where answers are passed in. | `Stop` | - | - |
| Wrapper | The tag around text written by others, passed to Claude to mark it as data and not instructions. | `<komado-message>` | - | - |

## Server and operations

| Term | Definition | Code | Avoid | Former name |
|---|---|---|---|---|
| Connected server | The server the app connects to, set in `config.toml`. | `server` | - | - |
| komado repository | The public repository that holds the app, the server and the spec. | - | - | - |
| komado server | The HTTP API that stores and delivers data and has no AI. | - | - | - |
| komado-ops repository | The private repository that deploys komado.dev and signs official builds. | - | - | - |
| komado.dev | The hosted komado service, a free sample offered on a trial and temporary basis, whose site is komado.dev and whose API server, the default server, is app.komado.dev. | `https://app.komado.dev` | - | - |
| Official build | The app signed and notarized with Developer ID for distribution. | - | - | - |
| Post | Information a user sends, such as questions, answers, clarification requests, images, HTML and links, called Posted Data in the terms of use. | - | - | - |
| Retention period | How long posts and events are kept: 90 days on komado.dev, and without limit on a self-hosted server that does not set one. | - | - | - |
| Self-hosted server | A komado server that an organization runs itself. | - | community edition | - |
| Sync | The app fetching changes at a fixed interval: 30 seconds in the foreground and 1 minute in the background. | `/sync` | - | - |
| Update feed | The Sparkle update information at `komado.dev/download/appcast.xml` that only official builds check. | `UpdateFeed`, `SUFeedURL` | appcast URL | - |
| ZDR | Zero Data Retention, a Claude for Enterprise setting under which Anthropic does not retain Claude Code inference data, supported for organizations from v0.4. | - | - | - |
