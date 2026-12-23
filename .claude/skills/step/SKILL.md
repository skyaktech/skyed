---
name: step
description: Build one step from PLAN.md and open a pull request
argument-hint: [step number]
disable-model-invocation: true
---

Do step $ARGUMENTS from PLAN.md, and nothing else.

1. Run `git fetch origin`, then start a branch from `origin/main`.
2. Read PLAN.md and CLAUDE.md. If a step in an earlier row of "Run order" isn't ticked, stop and tell me.
3. Turn the step's "Done when" into tests. Run them and show that they fail. Skip this for the prototypes in 2.1 and 2.2.
4. Write code until `make check` passes. Follow the rules in PLAN.md.
5. Have a subagent compare the diff with the step: is every requirement met and tested? Tell it to skip style. Fix the real gaps.
6. Tick the step's box, commit, push and open a pull request. Include the commands you ran and their output.
7. Stop. Don't merge, and don't start another step.

If "Done when" can't be met as written, stop and ask. Don't change it yourself.
