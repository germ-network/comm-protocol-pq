# Lexicons (draft)

Drafts of the atproto records the key directory uses. The namespace
`lexicon.placeholder` stands in until a lexicon root is chosen.

| Record | Holds | Signed by |
|---|---|---|
| `messaging.currentKey` | the current identity key and its most recent succession hops | the identity key |
| `messaging.keyPackage` | the last-resort KeyPackage and the relay host | the identity key |
| `messaging.bsky` | the contact policy against the Bluesky graph | the repo only |
| `messaging.authority` | the succession proofs an authority endorses, by hash, in the authority's repo | the repo only |

Protocol objects (`IdentityDescriptor`, `SuccessionProof`, the KeyPackage) are carried as
`bytes` in the encoding the protocol suite fixes; the lexicon doesn't restate their
structure. The signature inputs are defined by the protocol, not by these files.
