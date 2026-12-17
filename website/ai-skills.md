---
description: Free skills that teach AI coding agents how to write jobs, chains, retries and chunk jobs, and how to test them with Async Lib.
aside: false
pageClass: ai-skills-page
---

# AI Skills

Skills are short guides for AI coding agents, such as Claude Code, Cursor, Codex and GitHub Copilot. These skills tell your agent how to write jobs, chains, retries and chunk jobs, and how to test them.

They are free and open source (MIT), like the library.

| Skill | What it helps with | Source |
| --- | --- | --- |
| `async-lib-jobs` | Jobs, chains, retries, chunk jobs and schedules | [GitHub](https://github.com/beyond-the-cloud-dev/async-lib/tree/main/skills/async-lib-jobs) |
| `async-lib-testing` | Testing jobs, failures and finalizers | [GitHub](https://github.com/beyond-the-cloud-dev/async-lib/tree/main/skills/async-lib-testing) |

<llm-exclude>

<AiSkillExample />

</llm-exclude>

## Install

Run this in the root folder of your Salesforce project. You need Node.js.

```bash
npx skills add beyond-the-cloud-dev/async-lib
```

The installer asks which agent you use and copies the files to the right folder.

You can also copy the folders from `skills` by hand: to `.claude/skills` for Claude Code, or to `.agents/skills` for Cursor, Codex and GitHub Copilot.

The skills do not install Async Lib itself. For that, see [Installation](/introduction/installation).

## Try it

Ask your agent for something like this:

> Send changed accounts to our ERP in a job, retry 3 times when the ERP is down, and add tests.

The agent picks the right skill on its own. You don't need to name it.

## Update

```bash
npx skills update
```

## The whole API on one page

[For AI Agents](/ai-usage) lists every method, setting and field on one page. Point your agent there for a detail that the skills leave out.

## Something wrong or missing?

Open an [issue](https://github.com/beyond-the-cloud-dev/async-lib/issues) or a pull request.

Need help with your project? [Talk to us](https://beyondthecloud.dev/contact?utm_source=async-lib&utm_medium=docs&utm_campaign=ai-skills).
