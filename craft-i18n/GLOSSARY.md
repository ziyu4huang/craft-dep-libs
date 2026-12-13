# Glossary

**Crafting App**: one of the storytold applications that share these translations (WordCraft,
PdfCraft, PhotoCraft, ArtCraft, …).

**Locale**: a language (optionally with region) that strings are translated into.

**Source text**: the English text of a string, as written in the app. It is also the string's key:
English is never translated, only looked up.

**Context**: an optional label that tells apart two strings with the same source text but
different meanings (e.g. "Open" the verb vs. "Open" the state).

**Catalog**: one locale's translations of a set of strings.

**Shared string**: a string used by more than one Crafting App, translated once in the shared
catalog.

**App string**: a string used by one Crafting App only, translated in that app's own catalog.

**Override**: an app catalog's translation of a shared string; the app uses it instead of the
shared one, in that locale only.

**Translation**: a locale's text for a source text (and context).

**Correction**: a change to a shared string's translation that fixes an error, wrong in every app
that uses it: a wrong meaning, a misspelling, broken grammar, English left untranslated, or the
wrong script. A different but valid wording is a preference, not a correction, and goes in an
override.

**Plural forms**: the variants of one translation chosen by a count (e.g. "1 page" / "2 pages");
each locale has as many as its language's plural rules need.

**Pseudo locale**: a fake locale that marks every translated string, used to find text that
bypasses translation. Never shipped as a choice to users.

**Easter-egg locale**: a playful variant of English (Pirate Speak, Ye Olde Englishe) that users
find rather than pick from the usual list; written for fun, never reviewed or corrected like a
real language. Unlike the Pseudo locale, it ships in release builds.
_Avoid_: joke language, fun locale

**Pin**: the craft-i18n version a Crafting App's release embeds. The app moves it forward on purpose,
never automatically. "Pin" alone always means this one.

**Runtime pin**: the craft-libs version a Crafting App looks its translations up with. It decides how
translated text is shown (numbers, plural choice, direction marks), so moving it can change what
users see even when the pin stays put.

**Cutover**: the change after which a Crafting App takes its translations only from its pin and
keeps no catalogs of its own. Before it, new translations land in the app; after it, here.

**Freeze**: a pause on merging an app's catalog changes while its cutover lands, so no translation
is left behind in the app.

**Offered locale**: a locale a Crafting App lets its users choose. A locale the app has catalogs
for but doesn't offer (one its interface isn't ready for) still serves as a fallback.

**Language data**: the per-locale data that checks and breaks text, as opposed to translating the
interface: spelling dictionaries, hyphenation patterns and the suite word list. Never just
"dictionary", which is ambiguous.

**Spelling dictionary**: a locale's list of correct words and the rules that inflect them, taken
unchanged from an open-licensed upstream project.

**Hyphenation patterns**: a locale's rules for where a word may break at the end of a line, taken
unchanged from an open-licensed upstream project.

**Suite word list**: words every Crafting App accepts as correctly spelled (product names, units,
trade terms), written by the suite itself.

**User word**: a word a user or a document adds as correct. It belongs to the app it was added in,
not to Language data.

**Language build**: a release of a Crafting App that embeds the Language data of chosen locales
besides English, so those locales never need a download.

**Language pack**: one locale's Language data as a single download (its spelling dictionary,
hyphenation patterns and their licences), installed and removed together.
_Avoid_: dictionary download, language download

**Language data cutover**: the change after which a Crafting App takes its Language data only from
its pin and Language packs and keeps no word lists or patterns of its own. Separate from the app's
Cutover; neither waits for the other, and it needs no Freeze.

**Licence class**: how an upstream file's licence lets the suite ship it: **Embeddable** (may be
built into a release), **Download-only** (only as a separate, unmodified file in a Language pack)
or **Excluded** (never shipped).

**Suggestion**: a proposed translation from a logged-in contributor. It changes no catalog until a
Reviewer accepts it.
_Avoid_: submission, proposal

**Vote**: a contributor's support for one Suggestion. Votes rank Suggestions; they never accept one.

**Reviewer**: a trusted speaker of one locale who accepts or declines that locale's Suggestions. A
Reviewer is per locale, never global.

**Draft**: a Translation the app already shows but no Reviewer has accepted yet, such as a row of
an AI-assisted first catalog. A Reviewer's acceptance makes it an ordinary Translation.
_Avoid_: fuzzy, machine translation

**Diagram**: an editable arrangement of labeled shapes, such as a process, hierarchy,
cycle or relationship. Distinct from a numeric-data chart, so a locale's Diagram must not be
the same word as its Chart: both sit on the Insert tab. `ar`, `bg`, `de`, `et` and `uk` use a
schema/scheme word for this reason. In `sv` Diagram equals Chart (both "Diagram") by a native
speaker's choice, confirmed in craft-i18n#211, so it is a deliberate exception. In `da` and `hu`
the draft Diagram still equals Chart; the candidate words there already mean Figure or have
another main sense, so the choice waits for a native speaker. The checker lists these three as
known exceptions.

**Decorative Text**: text styled with fills, outlines, effects or geometric warping.
These feature names describe what the app does and are translated by meaning, not
kept as English brand names.

## Shared Diagram and Decorative Text wording

The WordCraft catalog uses the same terms as GridCraft
([storytold/gridcraft#3622](https://github.com/storytold/gridcraft/pull/3622), head `beae40d`)
for shared language/script variants, except `de` (Schema) and `uk` (Схема), which changed
here so Diagram differs from Chart; that GridCraft PR should adopt them before it merges. GridCraft's `pt` module is Brazilian Portuguese (`pt-br` here), its `sr`
module is Serbian Latin (`sr-latn` here), and its `zh` module is Simplified Chinese
(`zh-hans` here). Serbian Cyrillic and Traditional Chinese keep their own scripts.

| Locale | Diagram | Decorative Text |
| --- | --- | --- |
| cs | Diagram | Ozdobný text |
| de | Schema | Dekorativer Text |
| es | Diagrama | Texto decorativo |
| fr | Diagramme | Texte décoratif |
| it | Diagramma | Testo decorativo |
| ja | 図解 | 装飾文字 |
| ko | 다이어그램 | 장식 텍스트 |
| nl | Diagram | Decoratieve tekst |
| pl | Diagram | Tekst ozdobny |
| pt-br | Diagrama | Texto decorativo |
| ro | Diagramă | Text decorativ |
| ru | Схема | Декоративный текст |
| sr-latn | Dijagram | Ukrasni tekst |
| tr | Diyagram | Dekoratif Metin |
| uk | Схема | Декоративний текст |
| vi | Sơ đồ | Chữ trang trí |
| zh-hans | 图示 | 装饰文字 |

These are the agreed draft terms, not a claim of native-speaker review. The regression
test pins the shared values so later wording changes receive deliberate cross-app
review. Missing translations continue to fall back to English.
