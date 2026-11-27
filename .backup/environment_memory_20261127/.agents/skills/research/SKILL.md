---
name: research
description: Use when investigating original PVZ2 mechanics, external game projects, open-source implementations, reverse-engineering references, asset/animation formats, or alternative technical approaches. Do not use this instead of audit for inspecting the current PVZ2 repository.
---

# Game Research

## Purpose and boundary

Research external evidence and reusable game-development knowledge. This Skill does **not** inspect the current project's implementation in place of `audit`, and it does not make architecture decisions in place of `design`.

- `audit`: What does this project currently do?
- `research`: What do original games, other projects, source code, documentation, and community evidence show?
- `design`: Which option should this project choose, given its actual constraints?

## Procedure

1. **Search existing knowledge first.** Inspect `D:/PVZ/同人/资料库/INDEX.md` and the most relevant existing topic notes. Reuse and correct prior research rather than starting over. If the path is unavailable, record `BLOCKED`; do not silently invent a replacement knowledge base.
2. **Define the research question.** State the exact game mechanic, file format, engine behavior, pipeline stage, or implementation uncertainty. Separate the user's goal from any proposed implementation.
3. **Build multiple search routes.** Use at least three query variants when external search is needed. Search more than one evidence class where practical: source repositories, official documentation, code/issues, release notes, technical discussions, or captured in-game behavior.
4. **Identify the source of truth.** Prefer executable code, real data files, test cases, engine source/docs, or reproducible observations over README claims. Read relevant implementation and call sites, not just repository descriptions.
5. **Record provenance.** For each useful source, record repository/page URL, project/game version, branch/tag/commit when available, retrieval date, exact file/path/symbol, and what it proves.
6. **Preserve disagreements.** Do not merge conflicting sources into one confident claim. Record the competing explanations, their evidence, and what would distinguish them.
7. **Classify every conclusion.** Use `CONFIRMED`, `ASSUMED`, `UNKNOWN`, or `CONFLICTING`. A source can confirm behavior in its own version without proving the same behavior in this project.
8. **Translate, do not transplant.** Explain the source project's constraints and why its approach may or may not fit this PVZ2/Godot project. Check Godot 4.7 API compatibility before recommending engine-specific code.
9. **Propose the cheapest useful verification.** Prefer one narrow vertical slice or a reproducible probe over a broad rewrite. State the test, sample, expected observation, and what the result would prove.
10. **Return reusable knowledge.** Prepare a concise field note for the existing project reference library. Do not create a parallel archive unless the user explicitly asks.

## Required output

```text
Research question:
Existing notes consulted:
Sources and versions:
Confirmed findings:
Assumptions / conflicts / unknowns:
What this means for this PVZ2 project:
Options and trade-offs:
Smallest useful verification:
Suggested knowledge-base update:
```

## Stop conditions

Stop and report the gap when the source is unavailable, version cannot be identified, evidence conflicts materially, or a conclusion would require inspecting files not provided. Do not claim that an implementation works because a repository contains it.

## Restrictions

- Do not bulk-copy external source code, proprietary game assets, extracted resource packs, ROMs, or decompiled dumps into the project's knowledge base.
- Summarize in your own words and preserve source links and provenance.
- Do not recommend a stale or abandoned repository as a dependency merely because it is useful as historical evidence.
- Do not install tools, plugins, packages, paid services, or change the project's engine version without explicit authorization.
