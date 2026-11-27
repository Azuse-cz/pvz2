---
name: gameplay-review
description: Use when evaluating player-facing mechanics, plant/zombie behavior, game rules, level pacing, player feedback, difficulty, progression, or balance. Do not use this as a substitute for technical architecture review or code review.
---

# Gameplay Design Review

## Purpose and boundary

Evaluate whether a game feature works as a player-facing game system. This is separate from:

- `design`: technical problem definition and implementation/architecture trade-offs.
- `review`: read-only code, data, dependency, and regression review.
- `test`: execution of automated and manual verification.

A feature can be technically correct and still be confusing, uninteresting, unreadable, unfair, or poorly paced.

## Review sequence

1. **Restate the player-facing purpose.** What should the player understand, decide, do, and feel? Identify non-goals.
2. **Write the rule before judging it.** Define activation conditions, target selection, timing, costs, effects, interruption, stacking, immunity, death, and reset behavior as applicable.
3. **Trace the player loop:**

   `player information → player decision → player action → game feedback → consequence`

   Identify missing information, ambiguous feedback, decisions with no meaningful consequence, and consequences the player cannot anticipate.
4. **Check interaction cases.** For PVZ2-like systems, consider plant/zombie matchups, lanes/rows, range, armor layers, buffs, damage stages, plant food, projectile travel, animation timing, level modules/events, and simultaneous effects where relevant. Do not assume every feature needs every case.
5. **Separate concurrent capabilities from exclusive states.** A plant may shoot and produce simultaneously if the game rule requires it; death or stun may be exclusive states. This is a gameplay distinction, not an instruction to adopt a particular software pattern.
6. **Evaluate readability and feedback.** Can the player tell what happened, why it happened, and what can be done next? Consider animation, sound, hit feedback, UI, timing, and visual priority.
7. **Evaluate difficulty and balance only when relevant.** Identify the parameters, constraints, intended use cases, and edge cases first. Do not invent “balanced” numeric values. Use parameter sweeps, fixed-seed simulations, and playtests only when they add evidence.
8. **Check level context.** A mechanic's value can change with the available plant roster, zombie composition, wave timing, stage geometry, and resource economy.
9. **Recommend the smallest useful playtest.** Specify setup, actions, observed feedback, expected outcome, and failure conditions. Separate automated assertions from human judgment.
10. **Return findings with confidence levels.** Distinguish verified facts from design assumptions and open questions.

## Required output

```text
Feature / mechanic:
Player-facing purpose:
Rules and conditions:
Player information → decision → action → feedback → consequence:
Interaction and edge cases:
Readability / pacing / difficulty concerns:
Confirmed:
Assumed:
Unknown:
Recommended change (if any):
Smallest useful playtest:
Acceptance criteria:
```

## Severity

- `BLOCKER`: player cannot understand or use the mechanic, or it breaks a core rule.
- `HIGH`: significant unfairness, unreadable feedback, invalid interaction, or major pacing issue.
- `MEDIUM`: confusing edge case, weak feedback, or content/balance issue with a bounded impact.
- `LOW`: polish or optional improvement.

Always explain the player impact. Do not turn every preference into a defect.

## Restrictions

- Do not rewrite technical architecture while performing gameplay review.
- Do not force ECS, componentization, inheritance, or any other implementation pattern.
- Do not assume a familiar PvZ behavior is correct without identifying the relevant version/source or the user's intended rule.
- Do not mark a mechanic as playtested unless a human actually played the stated scenario.
