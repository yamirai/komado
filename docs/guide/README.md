# komado developer guide

komado lets an engineer's coding agent (Claude Code) hand a decision to the person who owns it, such as a
PdM or a designer, and brings the decision back into the session. This guide explains, in order,
how komado is put together, how one question travels through it, how to work on the code, and how
to run your own server.

[日本語版](./ja/README.md)

## Who this guide is for

- **Developers** who change the Mac app, the server or the API. You know Swift or TypeScript,
  HTTP and the basics of Claude Code, but not komado.
- **Operators** who run a self-hosted komado server for their organization.

## What you will be able to do

After reading it you can:

1. Name komado's parts (the app, `komado-mcp`, `komado-hook`, the server, the API spec and the
   private `komado-ops` repository), say what each is responsible for, and where each talks to
   the outside world.
2. Follow one question from Claude's `komado_ask` call to the moment the decision reaches the same
   Claude Code session, file by file.
3. Run the tests and builds locally, and change the API the way the repository expects (TypeSpec
   first, then the generated code, then the server and the app).
4. Start a self-hosted server with Docker Compose and choose its settings: the sign-in provider,
   HTTPS, file storage and how long data is kept.
5. Send a change that follows the repository's rules for decisions, terms and commit messages.

## The big picture

```mermaid
flowchart LR
  subgraph mac["Each user's Mac"]
    cc["Claude Code session"]
    mcp["komado-mcp<br/>(MCP server)"]
    hook["komado-hook<br/>(Stop / UserPromptSubmit)"]
    app["komado app<br/>(menu bar)"]
    cc -- stdio --> mcp
    cc -- hooks --> hook
    mcp -- Unix socket --> app
    hook -- Unix socket --> app
  end
  server["komado server<br/>(app.komado.dev or self-hosted)"]
  app -- HTTPS --> server
```

Only the app talks to the server. `komado-mcp` and `komado-hook` are small executables inside the
app bundle; they reach the app over a Unix socket and never go out to the network.

## Words you will meet

| Word | Meaning here |
| --- | --- |
| Agent | The AI coding agent a user works with, which asks through komado and receives the answers. komado works with Claude Code |
| MCP | Model Context Protocol: how Claude Code calls tools in another program. `komado-mcp` offers seven `komado_*` tools (chapter 6) |
| Hooks | Commands Claude Code runs at fixed points. komado uses `Stop` (Claude is about to finish its turn) and `UserPromptSubmit` (the user sends a prompt) |
| Skill | Instructions Claude Code loads when they are relevant; the komado skill says when and how to ask a person |
| Plugin | A bundle of a skill, MCP servers and hooks that Claude Code installs in one step. The app carries the komado plugin |
| Copy for your agent | Copying a question sent to you, wrapped as data, to paste into a session of your own agent for help deciding |
| OIDC | OpenID Connect, the sign-in standard komado relies on instead of passwords |
| TypeSpec | The language the API is written in (chapter 7) |
| `komado-ops` | The private repository that deploys komado.dev and builds the signed app; no komado code lives there |
| spec 4, D-088 | "spec 4" is section 4 of [`docs/spec.md`](../spec.md); `D-088` is a line in [`docs/decisions/`](../decisions/INDEX.md) |

Every other term follows [`docs/glossary.md`](../glossary.md).

## Chapters

| # | Chapter | Read it when |
| --- | --- | --- |
| 1 | [What komado does](./01-what-komado-does.md) | Always first: questions, roles, states and the principles behind them |
| 2 | [Architecture](./02-architecture.md) | You need the map: components, repositories, trust boundaries |
| 3 | [Local development](./03-local-development.md) | You are about to build or test anything |
| 4 | [A question, end to end](./04-a-question-end-to-end.md) | You want to see how the parts work together |
| 5 | [Inside the server](./05-server.md) | You change the server or need its data model |
| 6 | [Inside the Mac app](./06-mac-app.md) | You change the app, `komado-mcp` or `komado-hook` |
| 7 | [The API contract](./07-api-contract.md) | You add or change an endpoint or a schema |
| 8 | [Running your own server](./08-self-hosting.md) | You operate a self-hosted server |
| 9 | [Contributing](./09-contributing.md) | You are about to commit |

Developers usually read 1 → 2 → 3 → 4, then 5, 6 or 7 depending on the change. Operators can read
1 → 2 → 8.

## How this guide relates to the other documents

This guide explains; it does not decide. When it and one of these disagree, the other document
wins, and the guide should be fixed.

- [`docs/spec.md`](../spec.md): the implementation spec, the source of truth for behavior.
- [`docs/decisions/`](../decisions/INDEX.md): every decision (`D-NNN`) in one line each, in one file per
  area; the reasons are in the commits that carry `Decision: D-NNN`.
- [`docs/glossary.md`](../glossary.md): every term and its name in code. The guide uses its
  spellings.
- [`README.md`](../../README.md): installing the app and the short self-hosting instructions.

Code is referred to by file and function name rather than line numbers, which change often.

## A running example

Several chapters follow the same question:

> @tanaka, an engineer, is building the inbox screen with Claude Code. The design for the empty
> inbox is not settled, so Claude asks @sato, the designer, through komado: "Which empty state
> should the inbox show?" with two options, **A: an illustration with a short message** and
> **B: text only, with a button to connect Claude Code**, recommending B. @sato picks B and adds a
> note: "Keep the button label short."
