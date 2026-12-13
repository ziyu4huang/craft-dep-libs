# Easter-egg locales are English catalogs, kept out of review

English is the source text and is never translated, so this repo has no English catalogs
([ADR 0001](0001-tsv-catalogs-keyed-by-english.md)). We make one exception, for fun: Easter-egg
locales, playful variants of English that users find rather than pick. They are `en-pirate`
(Pirate Speak) and `en-yeolde` (Ye Olde Englishe, mock-archaic English). Each is a partial
`common.tsv`; a missing row shows the English source text, as for any locale.

They are written for fun and never reviewed or corrected like a real language. The Weblate
converter skips every `en-*` locale, so English is never offered as a translation target. They get
no spelling or hyphenation data, so proofing stays English. The source text stays English, so
the Craft-wide rule that English is the key still holds; only this repo's rule changes, and no
RFC is needed.

Hiding them belongs to the craft-libs runtime: an app marks them in its offered list, the
language list leaves them out until the user unlocks them, and setting one by code always works.
That change, and each app's unlock in its About dialog, are separate pull requests.

## Considered options

- **Real Old English (`ang`).** Rejected: nobody could review a dead language's software terms,
  and the joke is the point.
- **Private-use tags (`en-x-pirate`).** Rejected: the checker's BCP 47 parser rejects them;
  variant subtags (`pirate`, `yeolde`) parse and fall back to nothing.
- **Hiding in each app.** Rejected: every app would carry its own copy; the runtime already owns
  which locales are offered.
- **Always listed, under a "Just for fun" heading.** Rejected: an Easter egg is found, not listed.
