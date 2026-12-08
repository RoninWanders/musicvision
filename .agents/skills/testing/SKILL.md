---
name: testing
description: Test design rules. Use when writing, reviewing, or fixing tests, or when the user mentions TDD, "red-green", coverage, or flaky tests.
---

# Test design

One source of truth for what a good test is. The main session reaches it by trigger; the `test-writer` subagent has it preloaded.

## What a good test is
- Verifies behavior through a public interface. Its name reads as a line of the spec.
- Fails for one reason: the behavior broke.
- Asserts against a literal expected value.
- Mocks only at system boundaries: external APIs, time, randomness. Your own modules run for real; pass external clients in so a test can substitute them.

## Seams first
Before writing tests, list the seams (the interfaces the tests go through), one line each: what a test here catches, what it misses. For a feature, confirm the list with the user. For a bug, choose the seam that reproduces the real call-site pattern.

## Anti-patterns, each with its tell
- **Implementation-coupled**: mocks internal collaborators or inspects private state. Tell: the test breaks on a refactor that changed no behavior.
- **Tautological**: the expected value is computed the way the code computes it. Tell: the test cannot fail unless the test itself changes.
- **Horizontal slicing**: all tests written, then all code. Tell: many red tests at once, none driving the next line.
- **Weakened to pass**: an assertion loosened, skipped, or deleted. Tell: a test diff inside a fix commit.

## The loop
Red before green. One seam, one test, one minimal implementation per cycle. Watch each test fail for the expected reason before making it pass. Refactoring comes after green, in the `simplifier` and review stages.

Done when: every spec behavior in scope has a test that was seen red, then green.
