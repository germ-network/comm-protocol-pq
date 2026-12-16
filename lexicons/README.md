# Lexicons (draft)

Drafts of the atproto records the key directory uses. The namespace
`lexicon.placeholder` stands in until a lexicon root is chosen.

| Record | Holds | Signed by |
|---|---|---|
| `messaging.currentKey` | the current identity and its succession chain | the identity key |
| `messaging.keyPackage` | the last-resort KeyPackage and the relay host | the identity key |
| `messaging.bsky` | the contact policy against the Bluesky graph | the repo only |
| `messaging.authority` | placeholder: the successions an authority endorses, in the authority's repo | not designed |

Protocol objects (`Identity`, `SuccessionProof`, the KeyPackage) are carried as
`bytes` in the encoding the protocol suite fixes; the lexicon doesn't restate their
structure. The signature inputs are defined by the protocol, not by these files.
