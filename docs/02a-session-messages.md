# Session messages: envelope and content

Sessions are a primitive - users can generate them simultaneously or regenerate
them. We'll use a session coalescing strategy like [Sesame](https://signal.org/docs/specifications/sesame/)
to converge on one active session.

This churn isn't relevant to the application. So for session based conversations,
we'll define a **cohort** as a fixed set of recipients, defined by a long-lived
identity like an atproto DID.

Our sessions all bake the cohort into the MLS group state. An application
message in a session, where the sender is currently the delegate identity key
for the DID, is a valid application message for the conversation.

## Layers of a message

Alongside the application message, we enclose chunks of PQ objects
(public keys, ciphertexts) that the slimMLS draft lets us transmit separately.

```
outer AEAD ("header encryption")      key from the sender's epoch
├── chunks of PQ objects              as defined by the scheme
└── MLS application message           may be absent; ordered within a session
    └── CohortEnvelope                ordered within the cohort, per sender lineage (seq)
        └── Content                   one write to one slot
```

## The Cohort envelope

The cohort envelope gives us a way to transmit ordering and ride acks
on application messages. The application can model this as a stream of ordered
messages within each lineage; the lineages themselves are ordered by publication.

Sequence number resets across a lineage, we keep a single sequence for that lineage
across sessions.

Draft. Deterministic CBOR (RFC 8949 §4.2.1); unknown keys are ignored.

```
CohortEnvelope = {
  1 => uint                           ; seq: this frame's number in the sender's stream, from 1
  ? 2 => { + uint => Ack }            ; acks: the sender's view of members' streams; key: member's
                                      ; position in the cohort's DIDs, sorted bytewise
  ? 3 => bstr .cbor Content           ; content
  ? 4 => bstr                         ; thread (open: form and minting of the id)
}

Ack = {
  1 => uint                           ; high: highest seq received from that member's stream
  ? 2 => bstr .size (1..128)          ; bitmap: bit i set: high-1-i is missing; trailing zero bytes
                                      ; trimmed; absent: none missing
}
```

## Content

Draft. MIMI's semantics (draft-ietf-mimi-content), not its container as we
intentionally drop some functionality.

Delete, for example, has weak assurances in an interoperable deployment.
We expect to handle deletion with shared transcripts.

```
Content = {
  1 => bstr .size 16                  ; salt: MIMI salt
  2 => uint                           ; sentAt: ms since epoch
  3 => Body                           ; body
  ? 4 => MessageRef                   ; inReplyTo
  ? 5 => MessageRef                   ; replaces: the oldest instance the writer knows
                                      ;  (an older one may have been locally deleted)
  ? 6 => tstr                         ; fallback: plain text when the body can't be rendered
}

Body = {
  1 => uint                           ; type: see type codes
  2 => uint                           ; disposition: MIMI codepoints: 1 render, 2 reaction
  ? 3 => bstr                         ; content
  ? 4 => Attachment                   ; external
  ? 5 => AudioParams                  ; params: type 3 only
}

MessageRef = bstr   ; SequenceHash("comm-protocol/content-ref/1", sender DID, salt, content bytes)
```

| Type | Media | Body |
|---|---|---|
| 1 | `text/plain;charset=utf-8` | content |
| 2 | `text/markdown;variant=GFM-MIMI` | content |
| 3 | Opus in Ogg (RFC 7845) | external, params |

## Attachments

Draft.

```
Attachment = {
  1 => bstr                           ; sealHeader: salt ‖ commitment of the sealed container
  2 => bstr                           ; ciphertextDigest: storage name and fetch check
  3 => bstr                           ; plaintextDigest: content claim; the container's AAD
  4 => uint                           ; plaintextLength: cap before fetching; segment geometry
}

AudioParams = {
  1 => uint                           ; durationMs: a hint
  ? 2 => [* [uint, bstr]]             ; checkpoints: segment index, digest of the plaintext prefix
}
```
