# Working agreement for LLM assistants

This follows the Authorship section of the README.

- READMEs, `docs/` and `threat-model/` prose are written by humans. Don't edit them unless
  asked; suggest changes instead. When asked, limit edits to formatting, pseudocode and
  schema (CDDL, tables, lexicon JSON), plus the specific fix requested.
- `spec/` and `lexicons/` may be LLM-generated. Use normative language (MUST/SHOULD) only
  where it is meant.
- Keep authorship clean in `git blame`. Humans commit their own files, including any
  edits an assistant made there at their request, unless they direct the assistant to
  commit. Assistant commits are for assistant-authored content (`spec/`, `lexicons/`,
  generated schema), never mixed with a human's pending edits, and carry a
  `Co-Authored-By:` trailer naming the model.
- Don't reference private repositories, internal trackers or session-local notes from
  anything in this repository.
