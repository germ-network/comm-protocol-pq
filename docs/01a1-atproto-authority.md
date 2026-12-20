# Key Change Authority

If a user's devices share cryptographic state, and the user removes one,
how does an outside observer distinguish between the user and a removed,
possibly compromised device?

The key change authority (KCA) exists to be the tie-breaker. This lets us push
reasoning about device sets from other users, or the PDS, to a user-designated
authority that is responsible for resolving device set ambiguity.

The KCA has a very limited role - to endorse a key succession. It does so
by publishing it on atproto a list of the hashes of succcession proofs
it endorses, per DID that it serves.

## Designating an authority

A user can designate an authority in the `authority` field of each identity descriptor they create.
It is fixed for that descriptor; changing it requires a succession. 
This signals that any succession from this identity descriptor must be endorsed by the authority to be continuous. 
If we can't find an endorsement, the new identity key still
replaces the current identity key, but we treat the transition as discontinuous.

## The authority's records

Draft lexicon: [`lexicon.placeholder.messaging.authority`](../lexicons/lexicon/placeholder/messaging/authority.json)

```
messaging.authority          -- in the authority's repo; record key: the user's DID
  did:    did                -- the account served, equal to the record key
  proofs: [ bytes ]          -- hashes of the endorsed SuccessionProofs, oldest first,
                             -- as many as the authority keeps

  proof hash = SequenceHash("comm-protocol/succession-proof/1", encoded SuccessionProof)
```

where the proof hash uses the hash specified in the `from` identity key's protocol suite.
