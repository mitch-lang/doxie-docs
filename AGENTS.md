# Repository agent instructions

## Weigh the simple fix first

In December 2026, 33 of the 37 Codex review rounds on [pull request 17](https://github.com/mitch-lang/doxie-docs/pull/17) reviewed code that was later thrown away. `dxd serve` was slow partly because it started Pagefind through `npx`, which costs about 0.7 s per build. The agent knew from the start that installing Pagefind removes that cost with no code change. Instead, it built two workarounds, one after the other: showing pages before the search index was ready, then copying Pagefind's program out of npm's cache. The fix that shipped runs Pagefind through `npx`, as before, and shows a one-line tip to install it. With Pagefind installed, that gives the same speed.

To avoid this:

- Before writing code, list the cheap options, including "change no code, and tell the user what to install or set". Offer the simplest one to the user first, with what it costs and what it gains.
- Weigh what a feature costs against what it saves. Count its lines of code, the new security risks it brings and the review rounds it takes, against the time or trouble it saves. Running a program found in a cache or a temporary directory brings security work that rarely pays for a small speedup.
- Watch for a review loop that isn't converging. If about three rounds in a row find problems in the same part of a change, and each fix adds code for the next round to criticize, stop. Tell the user, and propose removing that part or using a simpler design. Don't wait for the user to ask.
- If a reviewer offers dropping a shortcut as one way to fix a finding, take that option seriously.
- When a workaround fails, go back to the simple option before trying another clever design.
