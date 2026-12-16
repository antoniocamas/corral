# Retrospective — WP-001-markdown-comments-to-agent

## What Worked
- 2026-11-16: [testing] The prototype's captured screens (before and after a paste, per harness) became the landing and prompt-state fixtures directly, so the pure functions were written against real screens and a new capture only had to fill gaps. A fresh capture also exposed a detail the design text missed (claude's prompt marker is followed by a no-break space, not a plain space), caught before any code relied on it.

## What Didn't Work

## Root Cause Analysis

## Action Items Summary
| Id | Action | Type | Status | Where it landed |
|----|--------|------|--------|-----------------|
