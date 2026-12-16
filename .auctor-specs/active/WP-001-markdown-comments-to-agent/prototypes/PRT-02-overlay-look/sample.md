# Plan: retry badge

## Goal

Show a retry badge on the job card so operators can tell
retrying from failed at a glance.

## Steps

1. Extract the retry predicate from the scheduler.
2. Add the badge to the job card.
3. Expose retry state on the status endpoint.

## Risks

The scheduler may not distinguish retrying from failed.
