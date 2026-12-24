# Comm Protocol (PQ): Specification

Status: draft.
This is generated from the design documents in [`docs/`](../docs/).
In a conflict, those documents govern intent; this one governs wire formats, hash and
signature inputs, and procedures. A conflict is a defect in one of them, to be reported.

`[Open: …]` marks a question not yet decided;
`[Editor's note: …]` marks a known inconsistency or an editorial choice to be confirmed.

## Abstract

This document specifies Comm Protocol (PQ), a protocol for post-quantum authenticated
and end-to-end encrypted communication between holders of atproto DIDs. A DID delegates
to one user-controlled post-quantum identity key at a time, published in the DID's
atproto repository and observed by independent key monitors. Identity keys hand off to
their successors through succession proofs signed by both keys, optionally endorsed by a
key change authority, so that peers can tell a continuous change of key from a
discontinuous one. Sessions between identities are MLS groups with post-quantum
ciphersuites. Inside them, a cohort envelope orders and acknowledges application
messages across the sessions of a fixed set of DIDs, and carries content adapted from
MIMI's content model. The document also specifies the migration from the predecessor
protocol's classical key directory.

## 1. Introduction

Comm Protocol (PQ) is a complementary set of protocols for:

- delegating from an atproto DID to a signing key that the user asserts is under the
  user's control, and rotating that key as the user's device set changes;
- forming end-to-end encrypted, peer-to-peer sessions between those identities with MLS
  [RFC9420];
- carrying messages between those identities over the Internet.

Goals:

- Confidentiality and authentication rest on post-quantum primitives only, except where
  this document names a classical dependency: the atproto binding (Section 6) and the
  migration link (Section 7).
- Sessions are self-contained. Whether a commit or message is valid in a session is a
  deterministic function of the session state and of objects carried or referenced by
  hash. No clock, and no mutable external state, enters that decision.
- Whether the end of a session speaks for a DID is a separate, mutable question,
  answered by the application from the key directory.
- Sessions are kept alive across continuous key changes, and are cheap to regenerate
  when a change is not continuous.

Non-goals:

- Client and server implementations. Some patterns are suggested or implicit.
- Groups with changing membership. Sessions here have fixed rosters; mutable groups and
  chat rooms are another primitive, not yet specified.
- Defending against compromise of the DID's own authentication (the PDS's signing key,
  the DID method). atproto is the final authority for who speaks for a DID.

Rationale is in the [README](../README.md) and the design documents.

## 2. Conventions and Terminology

The key words "MUST", "MUST NOT", "REQUIRED", "SHALL", "SHALL NOT", "SHOULD",
"SHOULD NOT", "RECOMMENDED", "NOT RECOMMENDED", "MAY", and "OPTIONAL" in this document
are to be interpreted as described in BCP 14 [RFC2119] [RFC8174] when, and only when,
they appear in all capitals, as shown here.

Numbered procedures are normative: an implementation MUST behave as if it performed each
step in order.

Wire objects are described in CDDL [RFC8610] and encoded in CBOR [RFC8949] under its
Core Deterministic Encoding Requirements. `‖` is byte-string concatenation. `u16(x)` and
`u64(x)` are the 2-byte and 8-byte big-endian encodings of an unsigned integer.
`utf8(s)` is the UTF-8 encoding of a string. `ε` is the empty byte string. `bstr .cbor X`
says what a byte string is meant to hold. If it does not decode as `X`, the object around it
is still valid.

Identity:
: A user-facing account, which persists across changes of key. A DID is one kind of
  identity; this document defines only the atproto claim, whose subject is a DID.

Identity key:
: The signing key that currently speaks for an identity. An identity has one current
  identity key at a time, and successions replace it. Its private key is held only by the
  user's devices.

IdentityDescriptor (descriptor):
: An immutable object binding a protocol suite, a public identity key and a claim naming
  the identity (Section 5.1).

IdentityDescriptorRef:
: The compact reference to an IdentityDescriptor: its suite followed by a hash of its
  fields.

Agent:
: A signing key to which an identity delegates, through its identity key, for one
  purpose. In MLS, an agent key is a leaf signature key, bound to the identity key by a
  LeafCredential (Section 8.4), directly or, in a 1:1 session, through the leaf's earlier
  keys (Section 8.1).

Context:
: What an agent is for: one 1:1 session, one bundle of sending groups, or the published
  KeyPackage (`prejoin`).

Lineage:
: A chain of descriptors linked by successions. The **genesis** of a lineage has no
  lineage reference and depth 0; its IdentityDescriptorRef is the **lineage id**. Every
  other descriptor in the lineage names the lineage id.

Depth:
: A descriptor's position in its lineage: 0 for the genesis, one more per succession.

Succession:
: A hand-off from one identity key to the next in its lineage, proved by a SuccessionProof
  signed by both keys (Section 5.2).

Continuous change, discontinuous change:
: A change of a DID's current identity key is continuous when every hop from the identity
  key a reader last knew to the new one is a valid, endorsed succession (Section 5.3), and
  discontinuous otherwise. A continuous change implies that the trust set behind the key
  is unchanged.

Key change authority (authority):
: A DID optionally named in an IdentityDescriptor, whose repository endorses successions
  from that descriptor (Section 6.3).

Key directory:
: The records in DIDs' atproto repositories that publish identity keys, KeyPackages,
  contact policy and endorsements (Section 6).

Key monitor:
: An independent service that follows the signed atproto repository stream and keeps a
  view of the key directory over time. It cannot issue keys (Section 6.4).

Pin:
: What a reader keeps per DID about what it has seen in the key directory (Section 6.2).

Cohort:
: A fixed set of DIDs. A cohort of two is a pair.

Session:
: An MLS-based construction giving continuous key agreement among a cohort: a 1:1 group,
  or a bundle of sending groups (Section 8). A cohort may hold several sessions at once;
  together they form its **pool**.

Sending group:
: In a bundle, the MLS group owned by one member, in which only that member commits and
  sends. A sending group is a Send Group in [DMLS]. Bundle, seat and SeatId are this
  document's terms.

Bundle:
: The sending groups, one per member, that make up one session among more than two DIDs.

Frame:
: One CohortEnvelope (Section 9.2), carried in one MLS application message or, for the first
  of a session, in its introduction (Section 8.6).

Stream:
: The sequence of frames that one sender sends to one cohort under one lineage, numbered
  by `seq`.

View (of a stream):
: A receiver's own record of which `seq` values it has taken from a stream (Section 9.2).

Thread:
: A conversation among a cohort, named by a thread id in the frame. One stream carries the
  frames of every thread.

Slot:
: The unit of last-write-wins state in content: a message, or one DID's reaction to a
  message (Section 9.4).

Write:
: One Content: the full current state of one slot.

## 3. Protocol Overview

```
┌──────────────────────────────────────────────────────────────┐
│ Application layer: binding status, cohorts, cohort envelope, │
│ content, introductions, rotation policy                      │
├───────────────────────────────┬──────────────────────────────┤
│ Session schemes: 1:1 MLS      │ Identity: IdentityDescriptor,│
│ group, sending groups         │ IdentityDescriptorRef,       │
│                               │ succession, LeafCredential,  │
│                               │ suites                       │
├───────────────────────────────┴──────────────────────────────┤
│ Transport: mailboxes on a relay; atproto publication         │
└──────────────────────────────────────────────────────────────┘
```

- **Identity keys** (Sections 4 and 5). A user holds one current IdentityDescriptor per
  DID, in a lineage. Its key signs each leaf's LeafCredential, per context.
- **Key directory** (Sections 6 and 7). The user's repository publishes the current
  IdentityDescriptor with its recent successions, a last-resort KeyPackage with the user's
  relay, and contact policy. Readers read it through key monitors, keep a pin per DID, and
  classify each change of identity key as continuous or not.
- **Sessions** (Section 8). MLS groups on a post-quantum ciphersuite. Whether a credential
  is valid in a session depends only on hash-checked objects, signatures and a lineage and
  depth rule, never on the key directory.
- **Cohort messages** (Section 9). Each MLS application message carries a frame that is
  numbered in the sender's stream for the cohort, acknowledges the other members' streams,
  and holds one write of content.
- **Transport** (Section 10). Opaque blobs put to mailboxes.

The life of a pair: each user publishes its records. The initiator reads the recipient's
records through its key monitors, founds a session from the recipient's KeyPackage and
sends a Welcome, which can hold its first message, to the recipient's relay. The recipient
inspects it and accepts, and both send frames. When a user's identity key changes, peers
classify the change: a continuous change keeps the session, and a discontinuous one gets a
new session while the application's conversation continues.

## 4. Protocol Suites

A protocol suite is a `uint16`. It fixes:

- the hash function `H` used for every IdentityDescriptorRef, SequenceHash and SequenceMAC
  [SEQUENCEHASH] this document defines under that suite;
- the encoding: the CDDL of the suite's objects and the domain-separation labels. Within
  a suite these are frozen;
- the identity-key algorithms a client MUST be able to verify, as codes from the TLS
  SignatureScheme registry [RFC8446], the registry MLS uses for signature schemes [RFC9420];
- the claim tags a client MUST support. A new claim kind requires a new suite.

A suite does not fix the identity key, which the user picks from the suite's set, nor
the MLS ciphersuite, which is negotiated per session and upgrades independently
(Section 8.3).

The suite number is a version: a higher number is newer and supersedes a lower one, and a
change of suite never goes to a lower number. Newer is not necessarily stronger.

| Suite | `H` | Identity-key algorithms | Claim tags | Use |
|---|---|---|---|---|
| 0 | SHA-256 | Ed25519 (`0x0807`) | atproto | verify-only migration root (Section 7) |
| 1 | SHA-256 | ML-DSA-65 (`0x0905`) [FIPS204] | atproto | v1 |

**Suite 0** is the predecessor protocol's classical key, read as an IdentityDescriptor. A
suite-0 descriptor is only ever derived from the predecessor's directory (Section 7.1). It
is always a genesis, with no authority, and is the `from` of hops to depth-1 descriptors
of suite 1 or later only, each linked by a SuccessionProof whose `sig_from` is an Ed25519
signature. Which of them is current is the key record's to decide. A client MUST NOT
create a suite-0 IdentityDescriptor except by that derivation, MUST NOT publish one as a
key record's `identityDescriptor`, and MUST NOT accept one as a leaf's descriptor in a
session.

### 4.1. Hashing and Signing

Every hash, signature and MAC this document defines is over a SequenceHash or
SequenceMAC [SEQUENCEHASH] of a fixed list of inputs, with a domain-separation label as
the customization string:

```
Hash_s(label; x_1, …, x_n) = SequenceHash(H_s, label; x_1, …, x_n)
```

where `H_s` is the hash of suite `s`. Labels have the form `comm-protocol/<name>/<n>`.
Each label has one fixed list of inputs. There are no optional inputs, and changing the
list requires a new label. Each input has exactly one byte form:

- an object enters by its reference (IdentityDescriptorRef, SlimKeyPackageRef, …), never
  nested. A SuccessionProof and a Content have none, and enter as they are encoded;
- an integer at the fixed width stated for it, big-endian;
- an absent value as `ε`;
- an enumerated value as two inputs, its tag and then its value;
- a string as `utf8(s)`;
- a variable-length list as one input: a nested SequenceHash of its elements under its own
  label, with the hash function of the suite of the hash that contains it. An empty list is
  not an absent value: it enters as the SequenceHash of no inputs. The one exception is the
  cohort's DIDs in a MessageRef (Section 9.4), which are inputs of their own.

An identity-key signature under label `L` is:

```
Sign(sk, L; x_1, …, x_n) = SigAlg.Sign(sk, M),   M = Hash_s(L; x_1, …, x_n)
```

with `s` the suite of the signing identity key. Under suite 0 the message is not `M` alone,
but `M` after a prefix (below).

- For ML-DSA, `M` is the message to pure ML-DSA (not HashML-DSA) [FIPS204], signed with
  the context string `utf8("comm-protocol/1")`. This keeps these signatures apart from
  other uses of the same key with the empty context.
- For Ed25519 (suite 0, `sig_from` only), the message to pure Ed25519 [RFC8032] is
  `utf8("comm-protocol/suite0-sign/1") ‖ M`, never `M` alone. The predecessor protocol
  [ACP] signs some untagged messages with the same key, one of which can be 32 bytes; the
  prefix keeps this signature apart from them. It is verified as [RFC8032] Section 5.1.7
  specifies, which rejects an `S` that is not below
  the group order. A verifier also MUST reject a non-canonical encoding of `A` or `R` and
  an `A` of small order, and uses the cofactorless equation `[S]B = R + [k]A`, with `k`
  reduced modulo the group order, so that every verifier reaches the same answer.

MLS's own signatures (leaf nodes, KeyPackages, framed content) use `SignWithLabel` as
[RFC9420] defines. They are unchanged, except that an application message in a 1:1 session
has none (Section 8.1).

## 5. Identity Keys and Descriptors

### 5.1. IdentityDescriptor and IdentityDescriptorRef

```cddl
IdentityDescriptor = {
  1 => suite                ; suite
  2 => TypedKey             ; key
  3 => Claim                ; claim
  4 => IdentityDescriptorRef / null   ; lineage: the lineage id; null for a genesis
  5 => uint .size 8         ; depth
  6 => did / null           ; authority
}

suite       = uint .size 2
TypedKey    = [alg: uint .size 2, pk: bstr]          ; alg: TLS SignatureScheme code
Claim       = [claim_tag: uint .size 2, subject: bstr]
IdentityDescriptorRef = bstr                                   ; u16(suite) ‖ digest
did         = tstr
```

[Editor's note: the integer map keys of IdentityDescriptor, SuccessionProof and
LeafCredential, and the numeric values of claim tags and context tags, follow the order of
the fields in the design documents and are provisional.]

- `suite`: the protocol suite (Section 4).
- `key`: the public identity key. `alg` MUST be in the suite's set.
- `claim`: the identity the key stands for. `claim_tag` MUST be in the suite's set. For the
  atproto claim (tag 1), `subject` is `utf8(DID)`, the DID as it appears in its DID
  document's `id`. DIDs are not canonicalised further: they are compared, sorted and
  hashed bytewise as that `id` gives them. A reader rejects a DID document whose `id`
  differs from the DID it resolved, even in case alone [ATPROTO].
- `lineage`: the lineage id, or null for a genesis.
- `depth`: 0 for a genesis, otherwise at least 1.
- `authority`: the DID of the key change authority (Section 6.3), or null.

The encoded IdentityDescriptor is its deterministic CBOR encoding. A decoder MUST reject
an IdentityDescriptor, SuccessionProof (Section 5.2) or LeafCredential (Section 8.4) that
is not in deterministic encoding, or that has keys other than those its schema defines (1
to 6 for an IdentityDescriptor, 1 to 4 for the other two): a field outside the hashed or
signed inputs would be unauthenticated, and new fields require a new suite. Hashes over
these objects are computed over the bytes as carried.

The IdentityDescriptorRef of an IdentityDescriptor `I` of suite `s` is:

```
IdentityDescriptorRef(I) = u16(s) ‖ Hash_s("comm-protocol/identity-descriptor/1";
                                 u16(s), u16(claim_tag), subject,
                                 u16(alg), pk,
                                 lineage, u64(depth), authority)
```

where `lineage` is the lineage id's IdentityDescriptorRef bytes, or `ε` when null, and
`authority` is `utf8(DID)`, or `ε` when null. The suite is outside the hash because it
selects the hash, and is repeated inside so that the digest commits to it. Under suites 0
and 1 an IdentityDescriptorRef is 34 bytes. Every signature takes an IdentityDescriptorRef
in this form. An object that holds a reference of another length, or of a suite the reader
does not support, does not decode. Such a value is malformed, not an unresolved reference.

Mutable data (the handle, the profile) is excluded. Applications key long-lived data by
lineage id and per-key data by IdentityDescriptorRef.

An IdentityDescriptor is **well formed** when it decodes under this schema; its suite is
one the reader supports; `alg` and `claim_tag` are in that suite's sets; `pk` has the
length its algorithm fixes (1,952 bytes for ML-DSA-65 [FIPS204], 32 bytes for Ed25519);
the atproto claim's `subject` and a non-null `authority` are non-empty UTF-8, with no other
syntax checked; and either `lineage` is null and `depth` is 0, or `lineage` is non-null and
of a suite no higher than the descriptor's own, and `depth` is at least 1. A suite-0
IdentityDescriptor is well formed only if it has the form Section 7.1 derives: `alg`
`0x0807`, a 32-byte `pk`, the atproto claim, null `lineage`, depth 0 and null `authority`.
Checking this needs no declaration record.

To **resolve** an IdentityDescriptorRef `r`, a reader obtains a candidate
IdentityDescriptor `I` (carried with `r`, cached, or fetched), checks that it is well
formed and that `IdentityDescriptorRef(I) = r`. A candidate that fails is discarded and
`r` stays unresolved.

### 5.2. Lineage and Succession

```cddl
SuccessionProof = {
  1 => IdentityDescriptorRef   ; from
  2 => IdentityDescriptorRef   ; to
  3 => bstr          ; sig_from: by the `from` identity key
  4 => bstr          ; sig_to: by the `to` identity key
}
```

```
sig_from = Sign(sk_from, "comm-protocol/succession/1"; from, to)
sig_to   = Sign(sk_to,   "comm-protocol/succession/1"; from, to)
```

Each signer hashes with its own identity key's suite. `sig_from` authorizes the new
identity key; `sig_to` shows that the new key is held. A succession needs both signatures:
an identity key that has no `sig_from` from its predecessor is not a successor, and starts
a new lineage at depth 0.

The **proof hash** of a SuccessionProof `P` is the raw digest:

```
ProofHash(P) = Hash_{s_from}("comm-protocol/succession-proof/1"; encoded P)
```

where `encoded P` is the bytes of `P` as carried, which are its deterministic CBOR
(Section 5.1), and `s_from` is the suite of the `from` identity key.

**Verifying a succession.** Given a SuccessionProof `P` and IdentityDescriptor objects `F`
and `T`, a reader:

1. Checks that `F` and `T` are well formed, that `IdentityDescriptorRef(F) = P.from`, and
   that `IdentityDescriptorRef(T) = P.to`.
2. Lets `lid(F)` be `IdentityDescriptorRef(F)` if `F` is a genesis, and `F.lineage`
   otherwise, and checks that `T.lineage = lid(F)`.
3. Checks that `T.depth = F.depth + 1`.
4. Checks that `T.claim = F.claim`. Moving between claims is not succession.
5. Checks that `T.suite ≥ F.suite`, and, if `F.suite` is 0, that `T.suite ≥ 1`.
6. Verifies `sig_from` under `F.key` and `sig_to` under `T.key`.

If every step passes, the succession is **valid**. Several valid proofs can exist from
one identity key (a fork). Validity alone does not make a hop continuous (Section 5.3).

### 5.3. Continuity

A **hop** is a valid succession from `F` to `T`. It is **endorsed** if `F.authority` is
null, or if the authority `F.authority` names has published `ProofHash(P)` for the DID
(Section 6.3).

A change from identity key `A` to identity key `B` of the same DID is **continuous** if
and only if:

- `A` and `B` have the same lineage id and `B.depth > A.depth`;
- the reader holds every hop from `A` to `B`, from the key record for `B` (Section 6.1.2) or
  from a key monitor (Section 6.4); and
- each of those hops is valid and endorsed.

Any other change is **discontinuous**: an unendorsed hop, a missing hop (including a pin
older than the oldest hop the reader holds), a different lineage, or a successor with no
proof.

Continuity is judged by each reader from its own pin, so two readers can disagree: a
lineage is continuous for a reader back as far as the hops it holds reach. A key and its
hop are written in one atomic write (Section 6.1.5), so an honest record always carries
its newest hop; an older hop is missing only because the owner trimmed it. A reader whose
pin is older than the oldest hop in the record MAY fetch the hops between from a key
monitor (Section 6.4). Hops verify on their own, signed by both keys, so the monitor
supplies bytes and is not trusted for them.

The key directory always decides the current key. A reader's current identity key for a
DID is the identity key in the DID's latest valid key record (Section 6.2), whether the
change to it is continuous or not. Continuity decides what follows:

| | Continuous | Discontinuous |
|---|---|---|
| Key-change notice | none needed | SHOULD be shown |
| Sessions (1:1 and bundles) | continue, with their secrets | a new session is formed with the new identity key; nothing from the old session reaches it |
| The cohort's conversation | continues | continues in the application, with a notice |
| That member's stream (Section 9.2) | continues | a new lineage starts a new stream at 1; if the new descriptor claims the same lineage, the reader opens a new view of the stream |

[Editor's note: `docs/01a` describes a group backed by one MLS group, where a
discontinuous member is re-added under application policy. That is a mutable group,
which this document does not specify. Sessions here have fixed rosters, so a
discontinuous change gets a new session.]

**A seat speaks for a DID** so long as the descriptor its leaf presents in the current
epoch is the reader's current descriptor for that DID or a predecessor of it to which the
change is continuous for the reader, including a predecessor in an older suite during a
suite migration (Section 6.1.5), and every descriptor the seat has presented is in that
descriptor's lineage. A seat presenting a predecessor has not yet taken up the current
descriptor (Section 11.2); an application MAY show that as pending.

A seat that presents a later descriptor of the current one's lineage does not speak for the
DID yet: the reader may not have read the new key record, or may be waiting for an
endorsement. It holds the seat's messages and reads the key record again, for as long as
Section 14.11 allows.

Whether a seat speaks for the DID is the application's to decide and display. It never
changes whether MLS accepts a commit or message (Section 8.4).

**Waiting for an endorsement.** An owner whose descriptor names an authority SHOULD publish
the new key record only after the authority has published its endorsement (Section 6.3),
so that an honest change appears unendorsed only for the lag between the two
repositories. A reader that finds no endorsement MAY hold the hop's classification for a
short wait of the application's choosing, to cover that lag, and then treats the hop as
not continuous. While it holds, the pin stays on the earlier descriptor (Section 6.2).

## 6. The atproto Key Directory

Rationale: [01a](../docs/01a-atproto-identity.md),
[01a1](../docs/01a1-atproto-authority.md).

The binding of an identity key to a DID is the presence of a valid key record in the DID's
repository. The binding is classical: it rests on the PDS, repository signatures and the
DID method [ATPROTO]. The identity key's signature on the record shows that the identity key
agrees to it.

### 6.1. Records

The records are atproto records [ATPROTO], with draft lexicons in Appendix A. The
namespace `lexicon.placeholder.messaging` stands in until a lexicon root is chosen, and is
abbreviated `….messaging` below. Protocol objects are carried as `bytes` in the encoding
their suite fixes.

| Collection | Record key | Holds | Signed by |
|---|---|---|---|
| `….messaging.currentKey` | the suite, in decimal with no leading zeros | the current IdentityDescriptor and its recent succession hops | the identity key |
| `….messaging.keyPackage` | the suite, in decimal with no leading zeros | the last-resort KeyPackage and the relay host | the identity key |
| `….messaging.bsky` | `self` | contact policy against the Bluesky graph | the repository only |
| `….messaging.authority` | the served DID | proof hashes the authority endorses | the authority's repository only |

#### 6.1.1. Format versions

Records grow by per-version signatures. A record carries a field `sigVn` for one or more
`n`, written in decimal with no leading zeros and from 1 to 65535; its **format version** is
the highest `n` present. Every signature covers `versions`, the sorted list of every `n` for
which a field `sigVn` is present, folded into one input:

```
versions_input = Hash_s("comm-protocol/versions/1"; u16(v_1), …, u16(v_k))
```

- A reader verifies the signature of the highest version that is both present and
  implemented by the reader, and reads only the fields that signature covers. It MUST NOT
  read fields outside every signature it knows. If it implements none of the versions
  present, it treats the record as absent.
- A field that version-1 readers must not ignore is published without `sigV1`, so those
  readers see no valid record rather than a partial one.
- Stripping a signature changes `versions`, so the remaining signatures fail.
- One version number spans record types: version N is the same release for the key and
  KeyPackage records.

This document defines version 1.

#### 6.1.2. Current key record

| Field | Type | Content |
|---|---|---|
| `identityDescriptor` | bytes | the encoded current IdentityDescriptor |
| `succession` | array of hop | the most recent hops to `identityDescriptor`, oldest first; empty only for a genesis |
| `did` | did | the repository's DID |
| `counter` | integer | the key-record counter: increases with every key-record write in this lineage, shared across suites; at most 2^53 − 1 |
| `sigV1` | bytes | the identity-key signature below |

A hop is `{ from: bytes, proof: bytes }`: an encoded predecessor IdentityDescriptor, and
the encoded SuccessionProof from it to the next descriptor (the next hop's `from`, or
`identityDescriptor` for the last hop).

```
sigV1 = Sign(sk, "comm-protocol/key-record/1";
             versions_input, IdentityDescriptorRef(identityDescriptor), chain, utf8(did),
             u64(counter), utf8(collection), utf8(rkey))

chain = Hash_s("comm-protocol/succession-chain/1"; proof_1, …, proof_n)
```

`proof_i` is the encoded SuccessionProof of hop `i`, as carried, `s` is the suite of
`identityDescriptor`, and `collection` and `rkey` are the record's own collection NSID and
record key.

A writer MUST keep the newest hop. How many older ones to keep is its choice, except during
the transition, when every hop stays (Section 7.2). Keeping hops lets readers that were
offline link their pin to the current descriptor.

#### 6.1.3. KeyPackage record

| Field | Type | Content |
|---|---|---|
| `keyPackage` | bytes | an MLSMessage with a SlimMLS KeyPackage ([SLIM] Sections 7 and 11) whose leaf credential is in the `prejoin` context |
| `objects` | array of bytes | the large objects the KeyPackage references, each in the TLS encoding that its reference hashes ([SLIM] Section 4): a key or a signature with its length in front, a credential as the `Credential` struct ([RFC9420] Section 5.3). They are in any order |
| `relay` | string | hostname of the account's messaging relay (Section 10) |
| `counter` | integer | the KeyPackage-record counter: increases with every KeyPackage-record write in this lineage, shared across suites; at most 2^53 − 1 |
| `sigV1` | bytes | the identity-key signature below |

```
sigV1 = Sign(sk, "comm-protocol/key-package-record/1";
             versions_input, IdentityDescriptorRef, SlimKeyPackageRef, utf8(relay),
             u64(counter), utf8(did), utf8(collection), utf8(rkey))
```

`IdentityDescriptorRef` is that of the key record's descriptor for the same suite. The
record has no `did` field: `did` is the DID of the repository the record was read from.
The large objects are covered through `SlimKeyPackageRef`, whose resolution checks them by
hash. A reader finds each by its hash, and ignores an entry that nothing references. `relay`
is signed with the KeyPackage because an initiator uses the two together.

The encoded `keyPackage` MUST be at most 4096 bytes, and a reader MUST refuse a longer one
without decoding it. This bounds the work before the signature is checked.

The KeyPackage is a last-resort KeyPackage, used by every initiator until replaced.

- In its MLS `lifetime`, `not_before` MUST be 0 and `not_after` MUST be 2^64 − 1, and a
  reader MUST reject any other value. This profile sets the maximum total lifetime of
  [RFC9420] Section 7.2 to the full range, so that no clock enters an add. Key
  replacement, not expiry, bounds the KeyPackage's life.
- The owner SHOULD replace it on a randomized schedule, and MUST replace it, with a fresh
  leaf key and a higher counter, on any device removal. That does not by itself stop the
  removed device from founding sessions with the old one (Section 14.9).
- After replacing it, the owner keeps the old KeyPackage's private keys until it has
  drained every mailbox, starting at least one day after the replacement, and MUST delete
  them once the absence horizon has passed since that day (Section 10.6). An initiator
  delivers a Welcome at most one day after it read the KeyPackage record from which it founded
  the session; reading the record again does not extend this. A Welcome kept for inspection
  keeps what it needs to be joined, and a 1:1 session keeps its own copy of the leaf's keys
  until this member's first commit with an UpdatePath.
- It is published whatever the contact policy.

#### 6.1.4. Contact policy records

`….messaging.bsky` holds `policy`, judged against the account's Bluesky social graph.
`policy` is an open set of values, of which this document defines one:

- `follows`: accounts this account follows are admitted.

No value admits every account, since that is not a decision about a social graph. An
account that admits nobody through this graph publishes no record for it.

Each social graph has its own collection and schema. A reader ignores graphs it doesn't
know, and a record with an unknown `policy` value admits nobody. An initiator is admitted
if any record admits it. With no contact-policy record, nobody is admitted by policy. These
records rest on the repository signature only. They feed the recipient's accept decision
and the relay's admission, never session validity, and the recipient enforces its own
current policy. A message that comes to the DID mailbox is judged by it too (Section 10.3).

[Open: links, an out-of-band way in that bypasses contact policy, are not yet designed.]

#### 6.1.5. Writing the records

1. A writer MUST read the current records before writing.
2. A writer MUST NOT write over the records of a newer client. It lists both collections, and
   writes neither record if one in either has a higher format version than it writes, or a
   suite that it doesn't support. If no client of the owner's wrote such a record, the owner
   deletes it first: anyone with write access to the repository can plant one.
3. A lineage has two counters, one for key records and one for KeyPackage records, each
   shared across suites. Each write of a record MUST carry a `counter` greater than any
   the lineage has published for that record type, and no greater than 2^53 − 1, so that
   it stays exact in JSON.
4. Records that change together MUST be written in one atomic
   `com.atproto.repo.applyWrites` call [ATPROTO], so that no reader or monitor sees one
   without the other. This includes:
   - a new identity key (key record) and its KeyPackage record;
   - both records of a suite, when the format version of either rises: a reader pins one
     version for the two (Section 6.2), so a record left at the lower one would be refused;
   - during the transition, a fresh `com.germnetwork.declaration` and the key record of
     its post-quantum successor (Section 7.3).
5. Only holders of the identity key can sign key and KeyPackage records. Holders
   serialize their writes: a writer SHOULD pass as `swapCommit` the commit that was current
   before it read the records, so that the write fails if the repository has changed since.

Key and KeyPackage records exist per suite, under the suite as record key. A suite
migration is a succession: the new suite's descriptor is in the same lineage as the old
suite's, at the next depth, and the new suite's key record carries the hop from the old
suite's descriptor, as the first post-quantum descriptor carries the hop from suite 0
(Section 7.2). During the migration both suites' records are published, and every write
carries both suites' records of each type it writes. In each write, for each record type,
the newer suite's `counter` MUST be the higher of the two, so that a reader moving to the
new suite never sees the counter fall or repeat. The new suite's key record keeps that hop
until the migration ends. A reader's current identity key for the DID is the one in the
newest suite it supports; for a reader that moves to the new suite, the change is continuous
through the hop. When the migration ends, the old-suite records are deleted and the
succeeded key stops signing.

[Open: how the older suite's identity key is replaced while a migration lasts, since a reader
pinned to the newer one finds no hop from it; and whether, after a discontinuous change during
one, a reopened view (Section 9.2) also takes frames from sessions formed with the older
suite's descriptor.]

### 6.2. Reading the Directory

**Sources.** A reader MUST obtain records through one or more key monitors (Section 6.4)
it has chosen independently of the DID's PDS, and MUST NOT rely on records fetched only
from the PDS.

**Repository proof.** A monitor's answer is not trusted as it stands. For every record it
reads, a reader:

1. MUST obtain the record as a CAR file [ATPROTO] holding the signed repository commit and
   the blocks on the path from the commit's root to the record. A reader MUST NOT accept a
   record delivered only as JSON.
2. MUST resolve the DID document and verify the commit's signature against the document's
   `#atproto` signing key, and check that the commit's `did` is the DID being read and that
   its `rev` is a TID.
3. MUST verify the inclusion proof: walk the repository's Merkle Search Tree from the
   commit's root to the record's path, checking each block against its CID, and use the
   record bytes the proof reaches. A valid proof of absence shows the record does not
   exist.
4. For did:plc, SHOULD verify the DID document from the PLC operation log rather than
   accept a resolved document as it stands.
5. Rejects the record if any step fails. It then behaves as if the record was unavailable.

These checks bind a record to the DID's repository, which is classical (Section 14.2).
The identity-key signatures of Section 6.1 bind its content to the identity key.

**Several monitors.** Records verify themselves, so a monitor can withhold a record or
serve a stale one but cannot forge one. A reader that asks several monitors needs no vote. It
first drops the key and KeyPackage records that are invalid or that its pin refuses (below).
Within a lineage it takes the record with the highest counter, and of two with the same
counter the one whose repository commit has the later `rev`, compared as TIDs [ATPROTO].
Between lineages it then takes the one whose commit has the latest `rev`. A record of a new
lineage that is only stale (below) is not dropped: otherwise a monitor that still serves the
pinned lineage would hide the new one of an owner who recovers from a far-future `rev`
(Section 14.2). Freshness hints, where a monitor gives them, are at most a reason to ask
another monitor.

**Pins.** For each DID it reads, a reader keeps:

- the current IdentityDescriptor, which includes its lineage id, depth and authority;
- the IdentityDescriptorRefs of the earlier descriptors from which the change to it was
  continuous, so that a seat presenting one still speaks for the DID once the hop is trimmed
  (Section 5.3). A discontinuous change clears them;
- the highest key-record `counter`, KeyPackage-record `counter`, depth and format version
  (Section 6.1.1) seen in that lineage;
- the CIDs of the key record and the KeyPackage record that carried those counters, which
  decide whether a record is byte-identical to the pinned one;
- the highest protocol suite seen for the DID;
- the latest `rev` of a repository commit from which it accepted a key record;
- the lineages seen superseded, in the order it saw them superseded;
- whether it has ever seen a post-quantum key record for the DID (Section 7.4).

**Reading a key record.** For DID `d`, a reader:

1. Fetches the `….messaging.currentKey` records of `d` and selects the one of the highest
   suite it supports. If that suite is lower than the pinned suite, the DID has no usable
   binding.
2. Checks that the record key is that suite in decimal with no leading zeros and that
   `did` is `d`, and decodes `identityDescriptor` as a well-formed IdentityDescriptor `C`
   of that suite with claim [1, `utf8(d)`].
3. Verifies the signature Section 6.1.1 selects under `C`'s key.
4. Checks that `counter` is at most 2^53 − 1 and not lower than the pinned key-record counter
   for the lineage, and the format version not lower than the pinned version. A record whose
   `counter` equals the pinned one MUST be byte-identical to the pinned record; otherwise it
   is rejected.
5. Decodes every hop, and checks that each proof's `to` is the IdentityDescriptorRef of
   the next hop's `from`, or of `C` for the last hop.
6. Compares `C` with the pin:
   - no pin: first contact (Section 14.2);
   - the same IdentityDescriptorRef: no change;
   - same lineage, greater depth: a change, classified by Section 5.3. The reader finds
     the pinned descriptor among the hops it holds, linked as in step 5, as the last hop whose
     `IdentityDescriptorRef(from)` is the pinned IdentityDescriptorRef; if none is, a hop is
     missing. Each hop from the
     pinned descriptor on is verified by Section 5.2 and its endorsement checked by
     Section 6.3. A hop that fails makes the change discontinuous, not the record invalid.
     Hops older than the pin are not verified;
   - same lineage, equal or lower depth: a rollback. The reader rejects the record;
   - a different lineage that the reader has seen superseded for this DID: a replay. The
     reader MUST reject the record. A reader keeps the set of lineages it has seen
     superseded for each DID it pins;
   - a different lineage, read from a commit whose `rev` is not later than the pinned one:
     probably a stale record. The reader rejects the record, unless the application accepts
     it as a discontinuous change, as below; the pinned `rev` then becomes that commit's,
     though it is lower. A pin with no `rev`, such as one to a classical key only, skips
     this check;
   - any other different lineage: a discontinuous change. The pinned lineage joins the
     superseded set.
7. Updates the pin to `C` with the counter, depth and version seen, and, unless step 6 set
   it, the later of the pinned `rev` and the one seen.

`rev` is a logical clock [ATPROTO]. A reader compares it only for order, never with a clock
of its own; filtering a `rev` too far in the future is a monitor's job (Section 6.4).

While a reader holds a hop's classification for an endorsement (Section 5.3), it does not
move the pin to `C`. A seat presenting `C` or a later descriptor of the lineage is ahead of
the pin meanwhile, and its messages are held (Sections 5.3, 8.2 and 14.11); seats still
presenting a descriptor the reader already accepts carry on. Of the held record, the pin takes
only that a post-quantum key record was seen (Section 7.4). The reader MUST NOT start a new
session with the DID meanwhile, since which key is current is open.

**Reading a KeyPackage record.** The reader verifies the record's signature under the
pinned descriptor of the same suite, checks that `counter` is at most 2^53 − 1 and not lower
than the pinned KeyPackage counter (and, if equal, that the record is byte-identical to the
pinned one) and that the format version is not lower than the pinned version, and checks
that the KeyPackage's leaf credential names that descriptor's IdentityDescriptorRef in the
`prejoin` context and is signed by its key. It also checks that the KeyPackage is valid by
[RFC9420] and [SLIM], that its ciphersuite is one of Section 8.3, that its capabilities list
`mls10`, that ciphersuite, the CredentialType of the record's suite (Section 8.4) and the
`slim_mls` extension ([SLIM] Section 12), that every reference in it resolves from
`objects`, and that `relay` is a hostname ([RFC1123] Section 2.1) in ASCII, of at most 253
bytes, with no trailing dot and no port, whose last label is not all digits.

**Reading a replaced KeyPackage record.** A 1:1 Welcome names the initiator's KeyPackage by
its SlimKeyPackageRef (Section 8.1), and the initiator may have replaced it since. A
recipient first reads the DID's current key and KeyPackage records. If the current
KeyPackage is not the one named, it asks its monitors for the record that held it (Section
6.4), when it first opens the Welcome, which it does on fetching it, and keeps that record
with the Welcome. It checks the record as it would a current one, except that:

- the commit's signature is checked under the DID document's current `#atproto` signing key
  or, if that fails, under an earlier one that the DID's history proves: for did:plc, the
  signing key of any operation in the DID's valid operation log that was not nullified,
  since a recovery nullifies operations that may name a thief's key. The reader does not ask
  when the commit was made, since `rev` is not a time. A method that proves no history, such
  as did:web, offers only the current key. If no such key verifies the commit, the record is
  unavailable;
- the record is not the current one, so the pinned counter, the comparison with the pinned
  record and the pinned format version do not apply;
- it never moves the pin, and it serves only to check the Welcome that names it. A reader
  MUST NOT found a session from it or use its `relay`.

The record is still checked under the DID's current descriptor for that suite, so a Welcome
does not outlive a change of the initiator's identity key. If the KeyPackage names another
descriptor, the recipient refuses the Welcome if the pin has that one as an earlier key
(above). If it doesn't, that descriptor may be one that the recipient has yet to read: it
holds the Welcome (Section 14.11), and accepts it only if the key record comes to name that
descriptor. While a reader holds a hop for an endorsement (Section 5.3), it holds the
Welcome too.

If no monitor has the record, the KeyPackage is an unresolvable reference (Section 14.11):
the recipient holds the Welcome and MUST NOT accept it.

**On failure.** A record that fails a check is treated as absent. A DID whose records are
absent, invalid or unresolvable has no usable binding: the reader MUST NOT start a new
session with it, and SHOULD show existing sessions with it as unverified. Failure never
changes the validity of an existing session (Section 8.4).

### 6.3. Key Change Authority

The authority is optional. A descriptor designates one in its `authority` field, which is
fixed for that descriptor because it is inside the IdentityDescriptorRef; changing
authority takes a succession. The authority matters only at a succession from that
descriptor. Nothing is checked against it before then.

The authority endorses a succession by publishing its proof hash. It cannot write as the
user's DID, cannot sign a succession, and cannot replace the user's key record. Removing a
device is the user's own newer key record at the PDS.

**The authority's record.** In the authority's repository, collection
`….messaging.authority`, there is one record per DID served, with that DID as the record
key:

| Field | Type | Content |
|---|---|---|
| `did` | did | the DID served; equal to the record key |
| `proofs` | array of bytes | proof hashes of the endorsed SuccessionProofs, oldest first |

The authority keeps as many proof hashes as it chooses. The record carries no signature
beyond the repository's; the post-quantum signatures are the proof's.

**Checking an endorsement.** For a valid hop from `F` to `T` of DID `d` with proof `P`, a
reader:

1. If `F.authority` is null, treats the hop as endorsed.
2. Otherwise fetches, through key monitors, the record with key `d` in collection
   `….messaging.authority` of the repository of the DID `F.authority`.
3. Checks that the record's `did` is `d`.
4. Computes `ProofHash(P)` with the hash of `F`'s suite. The hop is endorsed if that hash
   is in `proofs`. If monitors give different records, one that lists it is enough, so an
   authority can't take an endorsement back from a reader that is still shown it.
5. Otherwise the hop is not endorsed. The reader MAY hold its classification for a short
   wait before treating the hop as not continuous (Section 5.3).

One fetch per authority covers every hop whose `from` names it.

A PDS does not check the authority. It acts for the user, and an unendorsed key change is
legitimate: it is a discontinuous change (Section 5.3). Continuity rests on the reader's
own check (Section 6.2).

**Changing authority.** A descriptor's authority is fixed, so changing it takes a
succession to a descriptor that names the new authority. That hop, like any other, is
endorsed by the authority its `from` descriptor names: the old one. Neither the new
authority nor the proof alone endorses it. If the old authority does not endorse it, the
change is discontinuous (Section 5.3).

### 6.4. Key Monitors

A key monitor follows the atproto repository event stream (the firehose), or syncs
repositories, and keeps, per DID, a history of the key, KeyPackage, contact-policy and
authority records, and during the transition of `com.germnetwork.declaration`. It
serves its current snapshot of the key directory and, for a window, replaced KeyPackage
records (below).

- A monitor cannot issue keys. It can deny service, serve stale content, or split its view
  among requesters.
- A monitor's view of authority records makes a withheld, late, split or wrong
  endorsement visible, as it does for key records.
- A monitor applies the migration policy of Section 7.4 to the classical directory.
- A monitor SHOULD ignore a commit whose `rev` is further in the future than a tolerance of
  its choosing, as [ATPROTO] recommends. Readers do not check this themselves
  (Section 6.2).
- Initiators resolve through monitors, so a substitution an initiator could act on is in
  some monitor's state. An owner SHOULD watch its own records, and its authority's record
  for it, through its monitors.
- A monitor is a natural place for a transparency log.

**Replaced KeyPackages.** A recipient can open a Welcome after its initiator has replaced
the KeyPackage it names. A monitor SHOULD therefore keep each KeyPackage record, with its
repository proof, for one day plus the absence horizon (Section 10.6), 91 days, after it
sees the record replaced or deleted, and serve it by its SlimKeyPackageRef. That is how late
a recipient can need the record. The initiator may replace its KeyPackage as soon as it has
founded the session; it delivers the Welcome less than a day later, since it read the
recipient's KeyPackage record before that (Section 6.1.3); and the
recipient's relay keeps the Welcome for the absence horizon from then. The recipient keeps a
replaced KeyPackage's private keys as long, for the same reason. A monitor SHOULD NOT serve
the record by its reference for longer, whatever history it keeps, since a removed device
can use it for as long as it is served (Section 14.9).

A monitor verifies each record's repository proof (Section 6.2) before it stores it, and
serves the proof with the record; its check does not replace the reader's. It therefore
needs a source that carries signed commits and the blocks proving each record; an
unsigned stream, such as Jetstream, gives it nothing to verify.

Which monitors a client uses is the application's choice; it SHOULD include at least one
operated independently of the user's PDS. A monitor's query interface is outside this
document: it serves records with their repository proofs, and how it does so belongs to a
monitor specification. Combining monitors is in Section 6.2.

## 7. Migration from the Classical Directory

The predecessor protocol [ACP] publishes an Ed25519 key in a monolithic record,
`com.germnetwork.declaration` [DECLARATION]. This section links that key to a post-quantum
lineage by one succession hop.

### 7.1. Deriving the Suite-0 Descriptor

Given a DID `d` and its current `com.germnetwork.declaration` record `R` (record key `self`):

1. `R.currentKey` MUST be 33 bytes whose first byte is `0x03` (`curve25519Signing` in the
   encoding of [ACP]'s `TypedKeyMaterial`). Otherwise `R` contains no valid key, and `d` has
   no suite-0 descriptor.
2. Let `pk` be the 32 bytes after the type byte.
3. The suite-0 descriptor is

   ```
   { 1 => 0, 2 => [0x0807, pk], 3 => [1, utf8(d)], 4 => null, 5 => 0, 6 => null }
   ```

   and its IdentityDescriptorRef is computed by Section 5.1 with SHA-256.

No other key counts. The record's `continuityProofs`, which let the predecessor protocol
roll its key, are ignored, so a peer that knew only an earlier classical key sees a
discontinuous change.

### 7.2. The First Post-Quantum Descriptor

The first post-quantum descriptor of a lineage rooted at a suite-0 descriptor `Z` has
`lineage` = `IdentityDescriptorRef(Z)` and `depth` = 1. Its hop is an ordinary
SuccessionProof with `from` = `IdentityDescriptorRef(Z)`. `sig_from` is a pure Ed25519
signature [RFC8032] over `utf8("comm-protocol/suite0-sign/1") ‖
Hash_0("comm-protocol/succession/1"; from, to)` (Section 4.1), verified with the `pk` of
the hop's `from` descriptor `Z`. The declaration `R` is consulted only to judge whether
the classical key is valid (Section 7.4). `Z` names no authority, so the hop is continuous
on the proof alone. The hop is carried in the key record's `succession` list like any
other. While the transition lasts (Section 7.3), the owner MUST keep it there, so that the
classical key can be judged (Section 7.4) and a reader pinned to the classical key sees a
continuous change. Every later hop then stays too, since each leads to the next (Section 6.2).
The lexicon's limit of 64 hops therefore caps a lineage at 64 successions until the transition
ends; an owner that needs more starts a new lineage. After the transition the hops age out by
trimming.

### 7.3. The Transition

While the transition lasts, shipped clients read only `com.germnetwork.declaration`. A
client of this protocol:

1. MUST keep a valid declaration published, and answer shipped clients on the
   predecessor protocol.
2. When it starts a new lineage, MUST generate a fresh classical key, publish it in the
   declaration as the lineage's suite-0 root, and publish the first post-quantum descriptor
   with its hop, in one `applyWrites` (Section 6.1.5). A discontinuous change to a new
   lineage therefore rewrites both records.
3. MUST NOT change the declaration's key on a succession within a lineage.
4. SHOULD keep the declaration's contact setting (`messageMe.showButtonTo`) in step with
   its contact policy records.
5. SHOULD monitor its own declaration.

The suite-0 key signs the declaration while the transition lasts, and the one succession
hop, and nothing else in this protocol. The suite-0 descriptor outlives the transition as
the root of its lineage.

**The end of the transition.** A designated key monitor is authoritative for the cutover.
When it declares classical keys no longer valid, the transition has ended for every
party: monitors reject every declaration (Section 7.4), relays stop accepting classical
signatures (Section 10.3), and clients stop answering on the predecessor protocol. The
designated monitor is named by the deployment, not by this document.

Relays and clients learn of the cutover through monitors they already consult: from then
on the designated monitor rejects every declaration, so a classical key no longer
resolves as valid.

After the cutover, a client SHOULD delete its `com.germnetwork.declaration`, so that a
client reading it directly, without a monitor, finds no classical key. The suite-0
descriptor stays the root of its lineage: a reader already pinned past it never consults
the declaration, and one still pinned to it after the hop has been trimmed sees a
discontinuous change, unless a key monitor still has the hop (Section 5.3).

**Carrying relationships over.** A relationship on the predecessor protocol moves to this
one when either side delivers a Welcome to a mailbox grant it received over the
predecessor protocol. That grant bypasses the DID mailbox and contact policy, as a
standing grant would (Section 10.4). The messages that follow the Welcome don't: they take the
DID mailbox until the peer has given grants (Section 10.2), so the peer's contact policy
applies to them. The new lineage is rooted at the declaration key the peer already holds, so
the peer sees a continuous change (Section 7.2). If both sides start at once, the two
sessions join the cohort's pool (Section 8.5).

### 7.4. Validity of Classical Keys

A classical key is valid only if no post-quantum key has ever been published for the DID,
or the current post-quantum descriptor's lineage id is that key's suite-0
IdentityDescriptorRef and the hop from it is valid.

A reader of this protocol:

1. Once it has seen a post-quantum key record for a DID, MUST NOT accept the predecessor
   protocol, or a classical key on its own, for that DID.
2. Checks a classical key only through the suite-0 hop, as part of the key record.
3. Once a post-quantum key is published, uses the post-quantum contact policy and ignores
   the declaration's.

A key monitor applies this policy to its view, so that shipped clients reading through it
never see a classical key it rejects. A monitor MUST reject a declaration:

- whose key's suite-0 IdentityDescriptorRef is not the lineage id of the DID's current
  post-quantum descriptor, when one exists, or whose hop to depth 1 is missing from the
  current key record or invalid; or
- once the transition has ended.

The limits of this link are in Section 14.5.

## 8. Sessions

Rationale: [02](../docs/02-session-schemes.md).

A session is a primitive for continuous key agreement among a cohort. Its roster is fixed
for its life; changing membership means a new session. Sessions use no delivery service
to order commits. Members MUST reject external commits and MUST NOT publish a GroupInfo
with an `external_pub` extension. A session's MLS groups carry the cohort in their state,
and an application message in a session whose sender is currently the delegate identity key
of its DID is a valid message of the cohort's conversation.

This section states what this protocol requires of a session scheme: its credentials,
validity rules, inspection and pooling. The mechanics of the schemes themselves (group
creation, the commit discipline, leaf copying, PSK import, retention and recovery) are
specified by companion documents: [ONE2ONE] for 1:1 sessions, and a sending-groups
specification, not yet drafted. The `[Open]` markers below that name a scheme's mechanics
are deferred to them.

A 1:1 session's `group_id` commits to its cohort (Section 8.1). [Open, deferred to the
sending-groups specification: how a bundle's MLS groups carry the cohort, whether by
`group_id` construction or an extension.]

**Welcome replay.** The last-resort KeyPackage is used by every initiator, so a captured
Welcome to it can be sent again. A recipient MUST record, per KeyPackage it still holds,
the `group_id` of each 1:1 Welcome and the `bundle_id` of each bundle Welcome it has
accepted or disposed of, and MUST discard a Welcome that repeats one. It MAY drop the
record once it has deleted the KeyPackage's private keys (Section 6.1.3) and holds no
Welcome to that KeyPackage.

### 8.1. One-to-one Sessions

A 1:1 session is one MLS group of two members, created by the initiator, after which the
members take turns making commits with an UpdatePath.

- The initiator uses the recipient's published last-resort KeyPackage. The recipient joins
  from the Welcome, and no KeyPackage is returned.
- A leaf keeps its KeyPackage's `prejoin` credential, byte-identical, when a commit
  changes its leaf key. The new leaf key is bound by the framing signature under the leaf's
  current key ([SLIM] Section 9.4), so the credential certifies the leaf's chain root: the
  key the leaf held when it entered the group. A first commit needs no new credential, but may
  carry one.
- A member that takes up a new descriptor, whether or not its key is new, presents a new
  `2p_mls(group_id)` credential, which certifies the leaf's new key directly (Section 11.2).
  Any change of credential certifies the leaf's key directly; only an unchanged credential
  is carried by the chain.
- A member records, for each leaf, the credential that the leaf's key chains from, and each
  key the leaf has held (a digest is enough), since a commit can't move a leaf back to one
  (Section 8.4). A restore or a move to a new device carries this record. A member checks
  each link once, as it processes the commit that makes it. This is how a kept credential's
  identifiers are associated with the leaf's `signature_key` ([RFC9420] Section 5.3.1): the
  credential certifies the chain root, and each later key was bound under the key before it.
- A member commits only in its turn, so it cannot rotate while the peer is silent; the
  remedy is a new session.
- Application messages are not signed, a departure from [SLIM] Section 9.2. Only the two
  members can derive an epoch's keys, so a message that a member did not send came from
  its peer. Section 14.10 gives the cost.

Before a member's first commit, a holder of its KeyPackage private keys who lacks its
identity key can make that first commit onto a key of its own. Taking up a new identity key
is the remedy.

[ONE2ONE] specifies the scheme. Where the two differ, this document prevails.

This document relies on these parts of [ONE2ONE]:

- The initiator creates the group with the leaf of its own published KeyPackage, and its
  Add commit carries no UpdatePath, so both leaves start in the `prejoin` context with
  their KeyPackage keys.
- `group_id` is derived from a fresh seed and the SlimKeyPackageRefs of both members'
  KeyPackages, initiator first. Each KeyPackage's leaf credential names its member's
  IdentityDescriptorRef, so `group_id` commits to the roster. The recipient recomputes it
  during inspection.
- The Welcome is sealed whole to the HPKE init key of the recipient's KeyPackage, so that
  only the recipient can inspect it. Its `application_data` is the encoded introduction
  (Section 8.6), which the recipient reads during inspection. Messages that the initiator
  sends before the recipient accepts are held until it does (Section 10.2).
- After the one Add, no commit carries a proposal.

**The initiator's KeyPackage.** The Welcome names it only by reference, and the recipient
obtains it from the key directory, if need be after it was replaced. The recipient MUST NOT
accept the Welcome unless the KeyPackage's record passes the checks of Section 6.2, under
the initiator's current descriptor. It reads the initiator's key record again when it
accepts, and checks the KeyPackage record it kept under the descriptor it then finds.

**The recipient's KeyPackage.** A Welcome may be sealed to a KeyPackage that the recipient has
replaced, as long as it keeps the private keys (Section 6.1.3). If that KeyPackage names an
earlier descriptor of the recipient's current lineage, the recipient can accept, and its seat
takes up the current descriptor at its next commit. If it names a descriptor of another
lineage, the recipient MUST refuse the Welcome: its seat could never take up the current
descriptor (Section 8.4).

An initiator that takes up a new descriptor SHOULD found one new session, with its new
KeyPackage, with each recipient that has not answered in the initiator's active session with
it, since the recipient will not accept the earlier Welcome. Frames sent in the earlier
session may not reach the recipient. Those that do not are judged lost once the recipient
acknowledges a later frame, and only the user re-sends them (Section 9.3).

[Open, deferred to [ONE2ONE]: which member commits first, and recovery when a turn is
lost; whether the recipient's `prejoin` leaf may send application messages before its
first commit.]

### 8.2. Sending Groups

A session among more than two DIDs is a bundle of sending groups, following [DMLS]. One
member initiates the bundle by creating its own sending group, and the others construct
their own sending groups derived from it. Deriving the other members' groups from the
initiator's group is this protocol's addition to [DMLS]. Only a sending group's owner
commits in it.

This protocol requires of the sending-groups specification:

1. A seat identifier, `SeatId`: the TLS serialization of `struct { uint16 claim_tag;
   opaque subject<V>; }` from the seat's IdentityDescriptor, where `subject<V>` is a
   variable-length vector with the length header of [RFC9420] Section 2.1.2. Every valid
   successor credential yields the same `SeatId`, and the roster sorts by it.
2. A context spanning the bundle, `bundle(bundle_id)`, where `bundle_id` is unique and
   commits to the roster.
3. Credential checks (Section 8.4) run once, when the owner commits its own new leaf in
   its own sending group. A copy of that leaf into another group of the bundle inherits
   the verdict; checks that depend on the destination group (credential type, one leaf per
   user) still run there.
4. Leaf 0 of a seat's own sending group carries exactly the IdentityDescriptorRef that the
   seat's KeyPackage leaf carried.
5. Every group of a bundle lists the same protocol suites and required capabilities.
6. Every commit reaches every seat that fetches within the absence horizon (Section 10.6);
   a seat absent longer may find the bundle dead.
7. One owner commit per epoch, from honest devices.
8. After a seat rotates because one of its devices was removed, no owner sends in its own
   group after receiving that rotation without first copying it.
9. A joiner can inspect a Welcome, including every seat's IdentityDescriptor, and discard
   it with no state change.
10. Abandoned and coexisting bundles are tolerated.

Before accepting a bundle, a joiner checks the IdentityDescriptor seated for each DID
against its pin for that DID and against the DID's current descriptor (Section 5.3). A
seat whose change from the pin is continuous is accepted. A seat whose change is
discontinuous makes the bundle a new session with that DID's new identity key, shown with
a key-change notice; nothing from an earlier session reaches it. A seat whose descriptor
is not the DID's current descriptor, or whose key record cannot be fetched or verified, is
never accepted; the joiner holds the Welcome until it can resolve the seat.

[Open: leaf copying, PSK import, retention and the rest of the sending-group mechanics,
deferred to the sending-groups specification.]

### 8.3. Ciphersuite and SlimMLS

Sessions MUST use pure post-quantum authentication and encryption. v1 supports MLS
ciphersuite `0x0021`, `MLS_192_MLKEM768_AES256GCM_SHA384_MLDSA65` [MLSPQ]. The codepoint
is the draft's IANA request and may change before publication. All groups of a bundle use
one MLS ciphersuite. The protocol suite's hash (SHA-256 in suite 1) and MLS's hash
(SHA-384 under `0x0021`) are independent.

Sessions use SlimMLS [SLIM]: large post-quantum objects (keys, credentials, signatures,
ciphertexts) are replaced in MLS structures by hash references and carried out of band,
in the chunks of a put (Section 9.1) and inline in published records. A fetched object is
used only if its hash matches its reference. A member that cannot resolve a reference
MUST hold the message and retry, and MUST NOT reject it for the miss.

### 8.4. Leaf Credentials and Validity

Each protocol suite has its own MLS CredentialType, carrying a LeafCredential:

```cddl
LeafCredential = {
  1 => IdentityDescriptorRef      ; identityDescriptor
  2 => Context          ; context
  3 => uint .size 2     ; sig_alg: TLS SignatureScheme code of the leaf key
  4 => bstr             ; sig: identity-key signature
}

Context = [1, bstr]     ; 2p_mls: group_id of a 1:1 session
        / [2, bstr]     ; bundle: bundle_id of a bundle
        / [3, h'']      ; prejoin: empty until a topic is defined
```

```
sig = Sign(sk, "comm-protocol/leaf-credential/1";
           IdentityDescriptorRef, u16(context_tag), context_value, u16(sig_alg),
           leaf_signature_key)
```

There is exactly one signed credential per (identity key, context, leaf key); re-signing
would change the SlimMLS `CredentialRef`. The credential carries no time.

The CredentialType of suite `s` is `0xF000 + s` for suites up to `0x0FFF`, so `0xF001` for
suite 1. Suite 0 has none, since its descriptors never appear on a leaf (Section 4). The
body of the MLS `Credential` is the encoded LeafCredential in one variable-length vector,
as a `basic` credential carries its identity ([RFC9420] Section 5.3):

```
struct {
    CredentialType credential_type;     /* 0xF000 + suite */
    opaque leaf_credential<V>;          /* LeafCredential, deterministic CBOR */
} Credential;
```

[Editor's note: the CredentialType values are from the MLS private-use range and are
provisional.]

[Open: what a `prejoin` topic names.]

A commit that presents a new descriptor does not carry it. Its key record is published
first (Section 11.2), and members resolve the IdentityDescriptorRef from it; a member that
cannot yet resolve it holds the commit and fetches the record again.

**Validity of a leaf.** Every member checks, deterministically:

1. The leaf's credential type is one of the session's protocol credential types. These are
   exactly the LeafCredential credential types listed in the group's
   `required_capabilities` extension, which RFC 9420 makes every member support, so every
   member supports all of the session's suites.
2. The IdentityDescriptorRef resolves (Section 5.1), its suite matches the credential
   type, and its key algorithm and claim tag are in the suite's sets.
3. `sig` verifies under the identity key.
4. `sig_alg` and the signed leaf key are the leaf's or, in a 1:1 session, those of the
   leaf's chain root (Section 8.1).
5. The context is this session's (`2p_mls` with its `group_id`, or `bundle` with its
   `bundle_id`), or `prejoin` on a leaf whose credential has never been replaced. A
   `prejoin` value other than the empty byte string is invalid until a topic is defined.
6. No two leaves share a `(claim_tag, subject)`. An Add that would create a second is
   invalid.
7. When a leaf enters the group, its key is the key its credential signs. In a 1:1
   session, a member's first commit with an UpdatePath changes its leaf key, and a later
   commit may keep it. A commit that changes the key moves to one that leaf has not held
   before. A member MUST NOT move its leaf to a key it has published in a KeyPackage; the
   other member cannot check this.

**Replacing a leaf.** A new credential for an existing leaf MUST:

1. have the same `(claim_tag, subject)`;
2. have the same context, or move once from `prejoin` to this session's context with a
   fresh leaf key. A kept leaf key keeps a byte-identical credential. In a 1:1 session a
   credential is replaced only when the leaf takes up a new descriptor, whether or not its key
   is new, and the new credential certifies the leaf's new key;
3. if its IdentityDescriptorRef differs, be in the same lineage at a strictly greater
   depth. An equal or lower depth is a rollback, and a different lineage is invalid. A
   leaf may move several depths at once. No SuccessionProof is carried or checked:
   continuity is the key directory's question (Section 5.3);
4. have a suite that is one of the session's suites.

An unresolvable reference never makes a credential invalid; the member stalls and
retries. A member that learns from the key directory that a peer's change is
discontinuous stops using the session for the cohort and forms a new one (Section 5.3).

### 8.5. Several Sessions per Cohort

A cohort may hold several live sessions: simultaneous introductions, retries and
recoveries each add one. They form a pool, handled in the manner of Sesame [SESAME]:

- Each member keeps every session it holds for the cohort, receives on any of them, and
  sends on its active one.
- Any live session of the pool carries any of the cohort's threads.
- A session that seats, for some DID, a descriptor that is neither the reader's current
  descriptor for that DID nor a proven predecessor of it is not used to send.
- Inactive sessions are kept for in-flight messages for a while, then dropped.

**Converging on one active session.** When a member takes into its current view of a
sender's stream (Section 9.2) a message whose `seq` is higher than any there, the session
that carried it becomes the member's active session, unless that session is not used to send
(above). A held-back message carries a lower `seq`, so it can delay a switch but never
reverse one that a later message made. A session also becomes a member's active session when
the member founds or accepts it, whatever `seq` it has seen, so that a new session is always
a way out of an old one. In a 1:1 cohort the two members converge on the session the peer
last used; in a larger cohort, on the session of whoever spoke last.

### 8.6. Introductions

An introduction is the founder-supplied data a Welcome carries to the recipient. It
replaces the predecessor protocol's introduction objects, and is defined here because it
belongs to this protocol, not to a session scheme; the scheme only carries it
(Section 8.1).

```cddl
Introduction = {
  ; 1 is reserved for links (Section 6.1.4)
  ? 2 => { + uint => Supply },  ; grants: by member index, Grants for that member (Section 10.1)
  3 => bstr .size 32,           ; standingGrant: the founder's standing grant key (Section 10.4)
  ? 4 => bstr .cbor CohortEnvelope,  ; firstFrame: the founder's first frame in the session
  * int => any
}
```

- `grants` and `standingGrant` let each recipient reach the founder at once, before any
  other message. A recipient ignores entries for indexes other than its own. A founder that
  has no grants to give leaves `grants` out. A recipient that holds none then uses
  `standingGrant` (Section 10.4).
- `firstFrame` is the first frame the founder sends in the session, encoded as it would be
  in an MLS application message and numbered in the founder's stream like any other (Section
  9.2). A founder with nothing to say omits it.
- The recipient processes `firstFrame` when it accepts the Welcome, as a frame of that
  session, after `grants` and `standingGrant` and before any other frame of the session. If
  it does not decode as a CohortEnvelope, the recipient discards it, and the introduction
  stays valid.
- Before it accepts, a recipient may show the content to its user only once every check that
  accepting makes has passed. Until then nothing shows that the initiator wrote it.
- A recipient reads the introduction while inspecting the Welcome, before any change of
  state, and disposes of the Welcome if the introduction does not parse.

An introduction is as strongly the initiator's as any message of the first epoch (Section
14.10), and no more. The initiator signs the GroupInfo in the Welcome, but not the
introduction beside it, so whoever holds the private keys of the recipient's KeyPackage can
have replaced the introduction.

An introduction carries no descriptors or succession hops. To keep the Welcome small, a
recipient resolves each seat's IdentityDescriptorRef (Section 5.1) from that DID's key
record in the key directory (Section 6.2).

An introduction has no thread id of its own; `firstFrame` may name a thread (Section 9.2).

[Open: field numbers are provisional.]

## 9. Cohort Messages

Rationale: [02a](../docs/02a-session-messages.md).

### 9.1. Message Layers

```
put body
└── outer AEAD ("header encryption")   key from the sender's epoch; the scheme's
    ├── chunks of PQ objects           as defined by the scheme
    └── MLS application message        may be absent; ordered within a session
        └── CohortEnvelope             ordered within the cohort, per sender lineage
            └── Content                one write to one slot
```

- The outer layer and the chunks belong to the session scheme. Transport carries the body
  as opaque bytes.
- A put may hold chunks and no MLS message. It then carries no envelope and takes no
  `seq`.
- A sender MUST NOT send an envelope frame unless it carries user-initiated content. There
  are no acknowledgement-only frames and no timers. Puts that carry only chunks of a
  commit follow a user send and are allowed. MLS commits are outside this rule.
- In a one-to-one session a commit never causes a send of its own: its chunks ride with a
  user send, or follow one. Whether a seat in a sending group may commit without a user
  send is left to the sending-groups specification.

### 9.2. Cohort Envelope

```cddl
CohortEnvelope = {
  1 => uint .size 8             ; seq: this frame's number in the sender's stream, from 1
  ? 2 => { + uint => Ack }      ; acks: by member index
  ? 3 => bstr .cbor Content     ; content
  ? 4 => bstr .size 16         ; thread: absent for the cohort's default thread
  ? 5 => { + uint => Supply }   ; grants: by member index, Grants (Section 10.1)
  ? 6 => bstr .size 32          ; standingGrant: the sender's first or replacement standing grant (Section 10.4)
  * int => any                        ; unknown keys, ignored
}

Ack = {
  1 => uint .size 8             ; high: highest seq received from that member's stream
  ? 2 => bstr .size (1..128)    ; bitmap: bit i set: high-1-i is missing
  * int => any                        ; unknown keys, ignored
}
```

`seq` and `high` are at most 2^64 − 1.

**Streams.** A sender has one stream per cohort and lineage. The stream's lineage is the
lineage id of the sender's IdentityDescriptor in the MLS credential of the session
carrying the frame, so it is not on the wire. A succession keeps the lineage, and so the
stream, across every session of the pool. A new lineage starts a new stream at 1. A
lineage continues only together with its sequence state: a client that restores the
identity key without that state MUST start a new lineage. A frame numbered 0 has a wrong
`seq`: it is taken like any other, and 0 is never missing.

**Member index.** A member's index is its zero-based position among the cohort's DIDs,
each encoded `utf8(did)` and sorted bytewise. Every session of the cohort agrees on it
without reading a roster. The sender has an index too.

**Content.** Every frame a sender sends under this document carries `content`
(Section 9.1). `content` stays optional in the schema so that a later document may define
frames without it. A receiver processes a frame without `content` for its `seq`, `acks`,
`grants` and `standingGrant` only.

**Grants.** `grants` tops up the supply of mailbox grants the other members use to reach
the sender. It maps a member index to grants for that member alone, so members never
contend for one single-use address. A sender includes it when a member's supply is
running low (Section 10.1). A receiver ignores an entry for any index other than its own.
Every member can read every member's entries, so a dishonest member could spend another's
grants; grants only admit messages, so this is accepted.

**Standing grant.** `standingGrant` carries the sender's standing grant in this cohort:
its first, unless every member has joined a session whose Introduction carried it, or a
replacement. The sender includes it in every frame it sends until every member's
acknowledgement covers a frame that carried it (Section 10.4).

**Thread.** `thread` names a conversation among the cohort. It labels the frame and does
not split the stream. Every cohort has one default thread, which frames name by omitting
`thread`. Any other thread id is 16 random bytes, minted by the member who starts the
thread; no coordination is needed. A message is in the thread of its latest write (Section
9.4), so an edit or repair sent in another thread moves it there.

**Sending a frame.** A sender with lineage `L` in cohort `C`:

1. Sets `seq` to one more than the last `seq` it sent in stream `(C, L)`, starting at 1.
2. Adds `acks` entries by Section 9.3.
3. Sets `content` (Section 9.4) and `thread`.
4. Records the frame's `seq`, the slot it writes, and the session carrying it.

**Receiving a frame.** On an MLS application message in cohort `C` from sender `S` with
lineage `L_S`, or on the `firstFrame` of a Welcome it accepts (Section 8.6), a receiver:

1. Decodes the CohortEnvelope, ignoring unknown keys. On failure it discards the frame.
2. Records `seq` in its current view of stream `(C, L_S)`. It keeps the frame even if that
   `seq` is already recorded: MLS rejects a replay (Section 14.7), and a frame with a wrong
   `seq` must not displace the real one. If the frame is outside the view (below), the
   receiver skips this step and the next.
3. Processes `acks` by Section 9.3, and takes its `grants` and the `standingGrant`.
4. Keeps `content` as the bytes received. A failure to parse Content never fails the
   envelope.

When a peer's identity key changes discontinuously and the receiver accepts the change, the
receiver closes the old stream, counts its holes as lost, and starts a new view of that
peer's stream. The holes are the numbers it lacks below the highest it took: from 1 or, in a
view opened within a lineage, from the lowest it took, since the view before may have taken
the earlier ones. The count is the receiver's own, for its user. For the sender, only a
missing mark makes a frame lost (Section 9.3).

If the new descriptor claims the same lineage, the sender may not know that this receiver
judged the change discontinuous, and continues its numbering. The receiver then opens a new,
empty view of stream `(C, L_S)`, which takes frames only from sessions formed with the new
descriptor or a later one, whatever `seq` they start at, and never from an old session whose
seat moved to it. The new view starts empty, so the receiver's acknowledgements (Section
9.3) mark every earlier frame within the window as missing, and confirm nothing it took only
under the earlier descriptor. An earlier frame that still arrives from a session the view
takes is recorded like any other.

**Frames outside the view.** After a discontinuous change, a frame from a session formed
with an earlier descriptor is outside the current view. A receiver MUST NOT process the
frame's `acks`, `grants` or `standingGrant`: whoever holds the replaced key can have sent
it, and could otherwise settle frames that were sent to the new key. Whether to show its
`content`, in the thread it names, is the application's to decide.

The same holds once the sender's seat in a session presents a descriptor that is neither the
DID's current one, nor a predecessor to which the change is continuous, nor a later one of its
lineage (Section 5.3). A removed device can cause this by committing to a successor of its own
making, which MLS accepts (Section 8.4). The session is then over, as after a discontinuous
change, even if the seat later presents the current descriptor.

### 9.3. Acknowledgement and Confirmation

Entry `acks[i]` describes the stream of the member with index `i`, under the lineage that
member holds in the session carrying the frame. The acker's lineage, from the MLS sender,
says only whose view it is.

**Bitmap.** Bit `i` set means frame `high − 1 − i` is missing. The bitmap is at most 128
bytes, so the window is the `W` = 1024 frames below `high`, however long the bitmap received
is. A sender trims trailing zero bytes, and leaves out a bitmap that marks nothing. A
receiver accepts trailing zero bytes, and a byte that is left out marks nothing.

Bit `i` of the bitmap is bit `i mod 8` of byte `i div 8`, counting from the most
significant bit.

A view marks every frame it hasn't taken, also those before the first it received. A bit for a
number below 1 names no frame: a sender leaves it clear, and a receiver ignores it.

**Sender procedure.**

1. For each other member `X` whose stream it has news of, a sender includes
   `acks[index(X)]` with `high` and, if a frame within the window is missing, `bitmap`.
2. It includes the entry on every frame until a frame carrying the entry's current value
   is confirmed by `X`. A member whose stream it has no news of gets no entry.
3. It MUST NOT include an entry for its own index.

**Receiver procedure.** For each entry `(i, ack)` in a frame from member `S` with lineage
`L_S`, a receiver:

1. Ignores the entry, not the frame, if `i` is out of range or is `S`'s own index.
2. If `i` is its own index, applies the entry to its own stream. For each frame `f` it
   sent with `high − W ≤ f.seq ≤ high`:
   1. It uses the entry for `f` only if `f` was carried by a session in which `S` is
      seated under `L_S`. Marks from any other lineage of `S`'s DID, including a new
      lineage that joined the stream after `f` was sent, are ignored for `f`. So is an
      entry that arrives after `f` was closed (below).
   2. If the entry does not mark `f` missing, `f` is **confirmed** for `S`. Confirmation
      is sticky: a later missing mark for a confirmed frame is ignored.
   3. If the entry marks `f` missing and `f` is not confirmed for `S`, `f` is **lost**
      for `S`.
3. MAY use entries about other members to detect gaps in their streams.

Only an explicit missing mark makes a frame lost. A frame below the window, or one sent to a
member that never acknowledges, stays unconfirmed. Frames sent to a lineage that has since
closed, or to a descriptor whose change this member judged discontinuous, are closed when
the change is accepted: whether they were confirmed or lost no longer changes, and a client
offers no repair on that member's account. A repair made for another member is an ordinary
frame, and still reaches everyone in the session.

**Repair.** A lost frame is shown to the user as not delivered. A client MUST NOT re-send
content automatically. If the user re-sends, the repair is an ordinary frame whose Content
writes the slot's current state with `replaces` (Section 9.4); it is confirmed by its own
`seq`.

Acknowledgements sit above the session scheme and drive only delivered status and repair.
Delivered status in cohorts of more than two is available, not required. An
acknowledgement carries no proof of receipt beyond MLS authentication of the acker.

### 9.4. Content, Slots and Writes

Content adapts [MIMI]'s content model. It is deterministic CBOR with integer keys,
negative-integer keys for private use, and unknown keys ignored. It differs from [MIMI]:

- MIMI content is a positional array, with private-use keys only in its extensions map;
  Content is a map.
- `replaces` names the oldest instance of the slot the writer knows, not the first
  version.
- A reaction is one last-write-wins slot per reacting DID, not a message of its own.
- MessageRef covers the cohort, the sender's DID, the salt and the content, and is not
  truncated.
- `sentAt` has no counterpart in MIMI content.

```cddl
Content = {
  1 => bstr .size 16    ; salt
  2 => uint             ; sentAt: ms since the Unix epoch, when this write was sent
  3 => Body             ; body
  ? 4 => MessageRef     ; inReplyTo
  ? 5 => MessageRef     ; replaces: the oldest instance the writer knows
  ? 6 => tstr           ; fallback: plain text when the body can't be rendered
  * int => any                        ; unknown keys, ignored
}

Body = {
  1 => uint             ; type: Section 13.3
  2 => uint             ; disposition: 1 render, 2 reaction
  ? 3 => bstr           ; content
  ? 4 => Attachment     ; external
  ? 5 => AudioParams    ; params: type 3 only
  * int => any                        ; unknown keys, ignored
}

MessageRef = bstr
```

```
MessageRef = u16(1) ‖ Hash_1("comm-protocol/content-ref/1";
                             utf8(did_0), …, utf8(did_n−1),
                             utf8(sender DID), salt, content)
```

`did_0` … `did_n−1` are the cohort's DIDs in member-index order (Section 9.2). `content`
is the encoded Content, exactly as envelope key 3 carries it, without that byte string's own
CBOR header. The sender's DID and the salt keep identical messages apart and stop anyone but
the sender from constructing a collision; the cohort keeps a reference from resolving
against a copy re-posted in another cohort.

The hash is fixed by the content format, not by the sender's identity-key suite, so a
reference stays the same across a suite migration. The `u16` prefix names the hash, as an
IdentityDescriptorRef's does: `1` is SequenceHash over SHA-256 (`Hash_1`, Section 4), the
only value for this content format. A MessageRef is therefore 34 bytes. A receiver ignores a
write whose `inReplyTo` or `replaces` holds anything else.

| Type | Media | Body fields |
|---|---|---|
| 1 | `text/plain;charset=utf-8` | content |
| 2 | `text/markdown;variant=GFM-MIMI` | content |
| 3 | `audio/ogg; codecs=opus` [RFC7845] | external, params |

Receivers MUST accept types 1 and 2. A receiver that can't render a body shows
`fallback`. That includes a type 1 or 2 Body without `content`, or with `content` that is not
UTF-8. A receiver treats an unknown `disposition` as 1 (render). A type-3 Body
carries `external` and no `content`; a receiver ignores a write whose type-3 Body has
`content` or lacks `external`, and still processes the frame's `seq` and `acks`. Mentions
are carried inside type 2 Markdown.

**Slots.** Every message is a slot. A reaction slot is (target message, reacting DID).
Every Content writes one slot's full current state:

| Operation | Write |
|---|---|
| Send | a first instance, no `replaces` |
| Reply | a first instance with `inReplyTo` |
| Edit | the new body, with `replaces` |
| React | `inReplyTo` the target, type 1, disposition 2, `content` one reaction in UTF-8 |
| Remove a reaction | as React, with `content` a zero-length byte string |
| Repair | the slot's current state again, with `replaces` for a message |

- A write with disposition 2 and no `inReplyTo` has no slot, and a receiver ignores it. One
  of a type other than 1 is a reaction all the same.
- `sentAt` is the time of this write, by the sender's clock. It is the sender's claim and
  plays no part in ordering.
- `replaces` names the oldest instance of the slot the writer knows; an older one may
  exist. Receivers join instances into one slot by their `replaces` links.
- `inReplyTo` names one instance of its target, whichever the writer chooses of those it
  holds. While a receiver doesn't hold that instance, it can't tell which message is meant,
  since another write's `replaces` doesn't show who wrote the one it names. It shows such a
  reply without its link, and does not show such a reaction.
- A `replaces` naming an unknown slot is legitimate; the write creates the slot.
- **The latest write wins.** Writes to a slot are ordered by (lineage order, `seq`) of the
  writing DID. Of two with the same `seq`, the one whose MessageRef is bytewise greater is the
  later. Full-state writes are idempotent, so a lost write is fixed by any later
  one, and a late original loses to its repair.
- Only the slot's DID may write it. A receiver MUST ignore a write to a slot from any
  other DID. Authority sits on the DID, not the lineage, so a user can still edit after
  starting a new lineage.
- A receiver MUST key slots by the writing DID, which the session authenticates, together
  with the MessageRef. A write therefore only ever reaches a slot of its own sender, and a
  write naming another member's message, seen or not, cannot claim that member's slot.
- A receiver shows a message as edited only if it held an earlier version that differs in
  `body`, `inReplyTo` or `fallback`. A repair has a new `salt`, `sentAt` and `replaces`, and
  is no edit.

**Lineage order.** The lineages of one DID are ordered by publication: a lineage is newer
than another if the key record that first carries it comes at a later revision of the
DID's repository. Every receiver that sees the same repository history computes the same
order. A reader takes it from its pin (Section 6.2): the lineages it has seen superseded,
in order, then the current one.

A stream view reopened under the same lineage (Section 9.2) counts as newer than the view
it replaces. A write from a session formed with an earlier descriptor belongs to the view that
took frames from that descriptor, whether or not that view is closed. So it ranks the same
whether it arrives before or after the change. Receivers that judged a change differently can
still order writes differently, and so can the writer, which numbers a lineage as one stream.
This is accepted.

A DID has one reaction per message: of its reactions to any instance of the message that the
receiver holds, the latest counts. Several would need a set encoding.

Not supported: delete and unlike (removing a reaction is an empty write), expiry,
multipart bodies (a message has one Body with at most one attachment), MIMI topics
(threads take their place) and read state.

### 9.5. Attachments

```cddl
Attachment = {
  1 => bstr             ; sealHeader: salt ‖ commitment ‖ keyed snapshot of the sealed container
  2 => bstr             ; ciphertextDigest: storage name and fetch check
  3 => bstr             ; plaintextDigest: content claim; [RAAE]'s global associated data
  4 => uint             ; plaintextLength: cap before fetching; segment geometry
  5 => bstr .size 32    ; cek: the attachment's content-encryption key
  * int => any                        ; unknown keys, ignored
}

AudioParams = {
  1 => uint                  ; durationMs: a hint
  ? 2 => [* [uint, bstr]]    ; checkpoints: segment index, digest of the plaintext prefix
  * int => any                        ; unknown keys, ignored
}
```

- **Key.** The sender generates a fresh random content-encryption key for each attachment
  and carries it as `cek`, inside the encrypted frame (key transport). The key is not
  derived from the session's secrets, so an attachment can be referenced again,
  forwarded, or re-sent in a new epoch without being sealed or uploaded again. A frame
  carries at most one attachment.
- **Sealing.** The blob is sealed under SEAL-attachment ([SEAL] Section 7, over [RAAE]),
  SEAL's scheme for write-once content whose segments are checked one at a time, with
  AES-256-GCM and HKDF-SHA-256. It has 65536-byte segments and is keyed by `cek`.
  `plaintextDigest` is the global associated data `G` ([RAAE] Section 4.2.4), and the
  per-segment associated data `A_i` ([RAAE] Section 4.4.2) is empty. The scheme is fixed by
  this document and never named on the wire.
- **Layout.** This fixes what [SEAL] Section 4 leaves to the consuming protocol. The sealed
  blob is in the aligned layout ([SEAL] Section 4.2), with no prefix. Its leading slot runs
  from the end of the header to the next multiple of 65536. The first segment fills the
  slot, with the fewest segments such that none is empty. An empty plaintext is one empty
  segment, and a plaintext no longer than the slot is one segment, which ends the blob.
  Where no segment count fits, the slot is filled with zeros (none when the header ends on a
  multiple of 65536), and the plaintext is split into ceil(`plaintextLength` / 65536)
  segments, every one but the last full.
- **Digests.** `ciphertextDigest`, `plaintextDigest` and the digests in `checkpoints` are
  the 32-byte `LH` of [RAAE] Section 4.3 under that cipher suite: HMAC-SHA-256 with the key
  `utf8("raAE-LP-v1")`, over the whole sealed blob, the whole plaintext and the plaintext
  prefix. They are [RAAE]'s hash, not hashes of Section 4.1.
- **Checking.** Every member who decrypts the frame knows `cek`, so any of them could seal
  a different object under it. A receiver therefore checks each segment against the keyed
  snapshot in `sealHeader`, which the authenticated frame carries, never against a snapshot
  stored with the blob. The commitment alone is not enough: it binds the key and the
  parameters, not the content.
- **Storage.** The sealed blob is stored in the recipient's mailbox under
  `ciphertextDigest`. A receiver refuses to fetch more than `plaintextLength` implies,
  checks the fetched blob against `ciphertextDigest`, and keeps `cek` with the transcript
  entry until the blob is fetched.
- **Re-sending.** A re-sent frame carries the same `Attachment`. The sender keeps the
  sealed blob until the frame is acknowledged, and uploads the same bytes again only if
  the recipient's copy is gone; it never seals again.

## 10. Transport and Addressing

Rationale: [02b](../docs/02b-transport-and-addressing.md).

Every session uses header encryption, so what travels is an opaque ciphertext. This
section says how it reaches the recipient. A recipient's mailboxes live at a relay that
stores and forwards ciphertexts. The relay is trusted for availability only: MLS gives
integrity and confidentiality, and the relay takes no part in ordering, deduplication,
identity key or group state. It does not guarantee delivery; acknowledgements (Section 9.3)
and re-sent commits (Section 8.2) make delivery reliable above it.

The relay's wire interface (requests, payloads, challenges, responses) is defined by the
relay specification [PMR]. This section defines what the protocol requires of it.

[Open: [PMR], at the revision cited, has no way to register a standing grant, and defines the
signature on a DID-mailbox delivery only for Ed25519.]

### 10.1. Grants

A **grant** is permission to deliver to one mailbox. It is the primary means of reaching
a peer.

```cddl
Grant = {
  1 => bstr .size 32,   ; key: a symmetric secret
  2 => text,            ; host: the relay holding the mailbox
  3 => uint,            ; expiry: seconds since the Unix epoch
  * int => any
}
```

- The **issuer** is the recipient. It has the grant minted at its own relay, which
  registers the mailbox, and hands the grant to the peers who may deliver to it.
- The holder derives the mailbox's address at `host` from `key`, and authenticates each
  delivery with a MAC under `key` over the ciphertext and a nonce the relay issues, as
  the relay specification defines. `key` itself is never sent to the relay with a
  delivery.
- A grant lets its holder deliver, never fetch. Fetching needs the issuer's own
  credential at its relay.
- `expiry` is fixed when the grant is minted and never changes. An issuer sets it to the
  first 00:00 UTC at least 30 days after minting; every issuer uses this lifetime, so
  that an expiry says nothing about its issuer or holder. The relay accepts a delivery to
  a grant up to its expiry. A holder MUST NOT start a delivery to a grant within one day
  of its expiry. Expiry never feeds session validity and never limits retention
  (Section 10.6). Grants can be short because the standing grant (Section 10.4) never
  expires.
- A grant SHOULD be used for one delivery. A holder discards a grant once used or
  expired.

Grants ride wherever a sender can attach data:

- in a session's Introduction (Section 8.6), so a recipient can reply at once;
- in the cohort envelope's `grants` field (Section 9.2), where a sender tops up each
  member's own supply when it runs low;

`Introduction.grants` and `CohortEnvelope.grants` carry grants as a `Supply`, which groups
them by host and then by expiry so that neither repeats:

```cddl
Supply = [+ [
  text,                               ; host
  [+ [uint, [+ bstr .size 32]]]       ; expiry, then the keys that share it
]]
```

Each key, with the host and expiry it sits under, is one `Grant`. Keys stay independent,
so the relay may mint them. A receiver skips a group it cannot decode, whether a host's or
an expiry's, and keeps the rest.

**Supply.** No signal reports a member's supply. Each grant in a member's slice is that
member's alone, so a delivery to it tells the issuer that the member has spent it. A
grant counts toward a member's supply while it is unspent and more than 15.5 days,
half the longest lifetime, remain before its expiry. When an issuer sends a frame, it tops
up any member whose supply is below half a target of its own choosing, to that target (8 is
suggested). A session message from a member through the standing grant means that member's
slice is exhausted, and the issuer tops it up at its next send. A Welcome doesn't, since it
takes the standing grant whatever its sender holds (Section 10.2). A holder uses a member's
grants soonest-expiring first, and the standing grant when none is left. A grant whose
delivery was lost stops counting when it expires; no other margin is needed. An issuer that
accepts a discontinuous change of a member's identity key takes the member to have lost its
grants: it gives a full supply, and sends its standing grant again (Section 10.4).

**Minting.** An issuer SHOULD mint grants in batches, ahead of need and at randomized
times unrelated to any delivery, and draw top-ups from that pool, so that the relay
cannot tie a registration to the delivery it answers. A pool small enough to refresh
often keeps the grants it hands out well within their lifetime.

**Relay change.** After naming a new relay, an issuer mints grants only there, keeps its
old relay accepting until the last grant minted there has expired, and fetches from it
until drained. Once it has given a member grants at the new relay, that member's earlier
ones no longer count toward its supply. A holder that receives a member's grants for a new
host discards that member's grants for any other host.

Grants ride only frames with user content; a commit needs no carrier of its own, since its
chunks travel with such a frame (Section 9.1).

### 10.2. Starting a Session

A Welcome is delivered by one of three ways in:

- the **DID mailbox**, for a sender that holds no standing grant from the recipient, as at
  first contact (Section 10.3);
- the recipient's **standing grant**, for a sender that holds it, as after an exchange of
  messages (Section 10.4);
- while the transition lasts, a **grant of the predecessor protocol** (Section 7.3).

A recipient disposes of a Welcome that arrives at an ordinary grant (Section 10.1).

Until a member holds a grant or a standing grant from the recipient, the messages it sends
in the session follow the Welcome through the DID mailbox. They are ordinary bodies of the
session. A recipient that can't open one holds it until it accepts the Welcome (Section
14.11). A sender that holds a grant or a standing grant does not use the DID mailbox, where
the relay learns its DID.

### 10.3. DID Mailboxes

A recipient's relay keeps an authenticated mailbox for each sender DID, admitted by the
recipient's contact-policy records (Section 6.1.4). A delivery to it is authenticated by a
signature under the sender's current identity key, as the sender's key record names it
(Section 6.2), so the relay learns the sender's DID. The relay specification, which calls
this delivery a pair put, defines the signature and its input, so Section 13.4 has no label
for it. It MUST NOT use the ML-DSA context string `comm-protocol/1` (Section 4.1), so that
it can't be taken for a signature this document defines.

- The sender finds the relay from the recipient's KeyPackage record's `relay`
  (Section 6.1.3).
- The relay admits a delivery only if a contact-policy record of the recipient admits the
  sender. The recipient enforces its own current policy again on inspection.
- A DID mailbox carries any body: a Welcome, or a message from a sender that holds no grant
  and no standing grant from the recipient. The relay can't tell them apart. The recipient
  enforces its contact policy on each, also on a message in a session it has.
- The relay SHOULD limit how many entries and bytes it keeps for each sender DID, since a
  recipient can't tell what belongs to a Welcome before it accepts one.
- A recipient that declines or refuses a Welcome from the DID mailbox discards what it still
  holds from that mailbox, unless it holds another Welcome from there or has a live session
  with the sender. The same goes for a Welcome at a predecessor's grant (Section 7.3), but
  not for one at a grant or a standing grant: anyone who learnt of such a mailbox can put
  one there.
- While the transition lasts (Section 7.3), the relay also serves senders on the
  predecessor protocol, and accepts a delivery signed by a classical key that is valid
  under Section 7.4. Once the transition has ended, it MUST NOT accept one.

### 10.4. Standing Grants

A **standing grant** lets a peer who has exchanged messages with the issuer start a new
session without the DID mailbox.

- It is only a 32-byte key, with no host and no expiry. The holder delivers to the relay
  the issuer's KeyPackage record names, then proceeds as with a grant. A change of relay
  therefore carries every standing grant with it; the issuer registers its standing grants
  at a new relay before naming it.
- Each member issues one standing grant per cohort and sends it as `standingGrant`: a
  founder in the Introduction (Section 8.6), and any member in the cohort envelope
  (Section 9.2) while another member may not hold it.
- An issuer SHOULD register standing grants in batches, ahead of need and at randomized
  times, and take one from that pool when it starts or accepts a session. Registering one
  just after a DID-mailbox delivery would let the relay tie the standing grant, and every
  later delivery to it, to that sender.
- The issuer replaces it at its own discretion, in the cohort envelope's `standingGrant`
  (Section 9.2), repeated in every frame it sends until every member's acknowledgement
  covers a frame that carried it. It keeps the old one registered until every member's
  acknowledgement covers the replacement, or the absence horizon (Section 10.6) passes. A
  continuous succession of either party does not by itself call for a replacement: a standing
  grant lets its holder deliver, never fetch. After a discontinuous change of the holder the
  issuer SHOULD replace it, since whoever has the holder's old state can still deliver to it.
- A holder keeps the key from the frame with the highest `seq` in the issuer's current
  stream. A key from an Introduction never displaces one from a frame of the same lineage.
- It is honoured across any succession of the holder, continuous or not. It authenticates
  nothing; whatever arrives through it is judged on its own.
- A delivery to it is not subject to contact policy, and may carry a Welcome. The
  recipient's Welcome replay cache (Section 8) discards a repeated Welcome; the relay does
  not.
- It is the fallback when all of a sender's grants for a member have expired.
- A member that accepts a discontinuous change of an issuer's identity key drops every grant
  and the standing grant it holds from that issuer: the issuer may have lost the state that
  says which mailboxes are its own. The next Welcome and messages take the DID mailbox until
  the issuer gives new grants, so the issuer's contact policy applies to them.

### 10.5. Large Objects

Large objects (keys, credentials, signatures) travel inline in published records, or in
the chunks of a delivery. With no delivery service to fill a carrier per recipient, a
sender delivers one copy per recipient.

### 10.6. Retention and the Absence Horizon

The **absence horizon** is 90 days.

- The relay keeps each entry it accepts until the recipient acknowledges it, or until the
  absence horizon has passed since the relay accepted it. Retention runs from acceptance,
  not from any grant's expiry. A peer never deletes an entry.
- Grant expiry limits when a delivery is accepted, not how long it is kept. A sender
  whose grants for a member have all expired loses nothing: the standing grant remains
  (Section 10.4).
- A recipient that fetches at least once per absence horizon loses nothing its relay
  accepted. One absent longer may have lost commits; it learns so from an epoch it cannot
  reach, and comes back through a standing grant or the DID mailbox, with a new session.
- The absence horizon also bounds, each from its holder's own event: how long a sender
  keeps a commit for re-sending, how long a replaced standing grant stays registered
  (Section 10.4), and how long a replaced KeyPackage's private keys are kept
  (Section 6.1.3).

## 11. Rotation

Rationale: [01a](../docs/01a-atproto-identity.md), [02](../docs/02-session-schemes.md).

This section says how a user rotates keys, not why. The protocol does not see the reason
for a rotation; what the user's key state is made of, and which events call for a
rotation, are the user's own.

### 11.1. Tiers

A user rotates at three tiers:

- **Identity key.** A succession (Section 5.2) replaces the identity key and changes the
  user's IdentityDescriptorRef in every context.
- **Leaf.** Each session has its own leaf, with its own signing key once the leaf has
  changed the key it joined with (Section 8.1). A leaf rotates by a commit in that session,
  without changing the identity key.
- **Encryption keys.** HPKE keys change with every commit, as MLS provides.

The published KeyPackage (Section 6.1.3) is replaced on its own schedule.

### 11.2. Taking Up a New Identity Key

1. The owner MUST publish the new key record (Section 6.1.5) before any commit that
   presents the new descriptor. It SHOULD first read the record back through its key monitors,
   since peers can't resolve the descriptor while a monitor lags.
2. It then takes up the new descriptor in each context lazily, at its next commit there
   (Section 9.1).
3. A commit never carries the new IdentityDescriptor. Members resolve it from the key record
   (Section 8.4); a member that cannot yet resolve it holds the commit and fetches the
   record again (Section 14.11).
4. Until then, a seat presenting a predecessor to which the change is continuous still
   speaks for the DID (Section 5.3), and an application MAY show it as pending.

### 11.3. Triggered Rotation

When the owner believes key state may be held by a party it no longer trusts, it rotates
at once rather than lazily:

1. It makes a succession, replaces the published KeyPackage (Section 6.1.3), and rotates
   every context promptly, without waiting for its next user send where the session
   scheme allows it. A 1:1 session doesn't, since a commit waits for the member's turn and a
   user's message. There the owner founds a new session with the new KeyPackage (Section 8.5).
   The earlier session keeps the old leaf until a commit in it, or until it is dropped.
2. It revokes any relay credential that party held (Section 14.9).

A triggered rotation completes only as each context takes up the new leaf (Section 14.9).

### 11.4. Pacing

An owner SHOULD rotate the published KeyPackage, the identity key and its leaves in bundles on
randomized schedules, with a floor on the interval for each, so that routine and triggered
rotations look alike to peers and to the repository. The schedules are the owner's choice. A
leaf in a 1:1 session has none: it moves only with a commit in the member's turn (Section
8.1), and moving it with every such commit is enough.

### 11.5. What Peers See

Peers see one leaf per user in each context and one identity key per user. A user's leaf MAY
be backed by several components of its own, as a virtual client [VC]; a peer treats it as
one leaf. Client properties (`version`, `is_app_clip`) ride in a LeafNode extension
(Section 13.6), never in the descriptor.

A user that cannot carry its key state forward starts a new lineage, which peers see as a
discontinuous change (Section 5.3).

## 12. Extensibility

- **Suites.** New identity-key algorithms, hashes, claim kinds or encodings require a new
  protocol suite with a higher number. During a migration a session lists both suites and
  leaves move by succession; a bundle can migrate only if it was created listing both.
- **Hashed and signed objects.** IdentityDescriptor, SuccessionProof and LeafCredential
  are frozen per suite; unknown keys make them invalid.
- **Records.** Key and KeyPackage records grow by per-version signatures (Section 6.1.1).
  Fields outside every known signature are not read.
- **Application objects.** Introduction, CohortEnvelope, Ack, Content, Body, Attachment and
  AudioParams ignore unknown keys. Content's negative-integer keys are for private use.
- **Content types** get new codes; none is ever named by a media type string on the wire.
  An unknown type is shown by its `fallback`.
- **Contact policy.** A new social graph gets its own collection. A record with an
  unknown value admits nobody.
- **Labels.** Changing any hash or signature input list takes a new label version.
- **MLS.** Clients list every ciphersuite, credential type, extension and proposal type
  they support, plus GREASE values.

## 13. IANA Considerations

This document makes no IANA requests. The values below are defined by this document and
maintained with it. Were this protocol to require IANA parameters, these tables would
seed the registries.

### 13.1. Protocol Suites

| Value | Hash | Identity-key algorithms | Claim tags | Reference |
|---|---|---|---|---|
| 0 | SHA-256 | `0x0807` (Ed25519) | 1 | this document, Section 7 |
| 1 | SHA-256 | ML-DSA-65 | 1 | this document |

Values are `uint16`, assigned in increasing order.

### 13.2. Claim Tags

| Value | Name | Subject | Reference |
|---|---|---|---|
| 1 | atproto | `utf8(DID)` | this document |

[Open: reserved values for self-certifying and handle claims.]

### 13.3. Content Types

| Value | Media | Reference |
|---|---|---|
| 1 | `text/plain;charset=utf-8` | this document |
| 2 | `text/markdown;variant=GFM-MIMI` | this document |
| 3 | `audio/ogg; codecs=opus` | this document |

### 13.4. Domain-Separation Labels

| Label | Inputs | Section |
|---|---|---|
| `comm-protocol/identity-descriptor/1` | suite, claim tag, subject, alg, pk, lineage, depth, authority | 5.1 |
| `comm-protocol/succession/1` | from, to | 5.2 |
| `comm-protocol/succession-proof/1` | encoded SuccessionProof | 5.2 |
| `comm-protocol/versions/1` | format versions, each `u16` | 6.1.1 |
| `comm-protocol/suite0-sign/1` | a raw prefix to the Ed25519 message, not a SequenceHash label | 4.1 |
| `comm-protocol/key-record/1` | versions, IdentityDescriptorRef, chain, did, counter, collection, rkey | 6.1.2 |
| `comm-protocol/succession-chain/1` | proofs | 6.1.2 |
| `comm-protocol/key-package-record/1` | versions, IdentityDescriptorRef, SlimKeyPackageRef, relay, counter, did, collection, rkey | 6.1.3 |
| `comm-protocol/leaf-credential/1` | IdentityDescriptorRef, context tag, context value, sig_alg, leaf key | 8.4 |
| `comm-protocol/content-ref/1` | cohort DIDs, sender DID, salt, content | 9.4 |

The ML-DSA context string is `comm-protocol/1`.

### 13.5. Context Tags

| Value | Name | Value field |
|---|---|---|
| 1 | `2p_mls` | `group_id` |
| 2 | `bundle` | `bundle_id` |
| 3 | `prejoin` | empty until a topic is defined |

### 13.6. MLS Registrations

One CredentialType per protocol suite for the LeafCredential, `0xF000 + suite`
(Section 8.4, provisional), and a LeafNode extension type for client properties, both
taken from the MLS private-use range. [Open: the extension type's value, and the encoding
of the client properties.]

## 14. Security Considerations

The threat model is in [`threat-model/`](../threat-model/README.md). This section maps its
adversaries onto the mechanisms above.

### 14.1. Session Validity Is Separate from the Binding

Whether MLS accepts a credential depends only on hash-checked objects, ML-DSA signatures
and the lineage and depth rule. No clock, pin or directory state enters it, so every
honest member computes the same answer, sessions don't fork over identity keys, and session
validity is post-quantum end to end. Everything mutable or classical is in the binding,
which feeds the application's add, accept and display decisions only.

Sessions don't check succession, so any descriptor with the right DID, lineage and depth
passes the replacement rule. A removed device that still holds the identity key can
therefore advance its seat in a session. Members learn of it only from the key directory,
and the remedy is a new session.

An IdentityDescriptor's `lineage` and `depth` are claims by its own key; only succession
proofs tie it to the lineage. Outside a session, two descriptors that share a lineage id
with no proofs between them prove nothing, which is why a discontinuous change never
continues the old stream (Section 5.3).

### 14.2. The PDS and First Contact

The PDS holds the atproto signing key and can publish any record as the user, including a
new identity key. atproto is the final authority for who speaks for a DID, so readers follow
the latest key record. The protocol bounds this rather than preventing it:

- under a pin, a forged key or KeyPackage record fails its identity-key signature, and a
  replayed one fails its counter;
- a new identity key substituted by the PDS is a discontinuous change: it is surfaced,
  gets a new session, and receives no secrets from the old one;
- at first contact the reader has no pin, so whom it encrypts to rests on the classical
  binding. First-contact confidentiality, the first message's included, is bounded by the
  PDS and the DID method;
- the pinned `rev` is the repository's own claim, which a far-future value can abuse
  (below);
- key monitors make a substitution visible to the owner.

**A far-future `rev`.** Relays and monitors are expected to ignore a commit whose `rev` is
far in the future ([ATPROTO], Section 6.4). A reader that accepts one all the same, forged
with the repository key or left behind when the repository was restored, then sees every
honest new lineage as stale. Changes within the pinned lineage still pass. The application
can accept the new lineage as a discontinuous change (Section 6.2), which also resets the
pinned `rev`; until it does, the DID has no usable binding. While any monitor that the reader
asks still serves the far-future record, that record wins over the owner's new lineage
(Section 6.2), so the application isn't offered the new one until none does. The cost is
that a truly stale record can be accepted the same way, so the application should show that
the record looks stale. A lineage already seen superseded is always refused: if the
far-future commit carried an attacker's identity key and the reader accepted it, the owner
recovers with a new lineage, as after any forged change.

Contact policy and the Bluesky follow graph rest on the repository signature only. A
malicious PDS can open or close an inbox by forging them. They feed accept decisions,
never session validity.

**The DID method.** The DID document is as trustworthy as its method. For did:plc, the
PLC directory can deny service or serve a stale log, but cannot forge an operation signed
by the DID's rotation keys, which a reader can check against the log (Section 6.2). For
did:web, the document is whatever the web host serves, so the host, or whoever controls
its DNS or TLS, can forge it outright.

**The classical binding** is an authentication dependency at the time of contact, not a
harvest-now-decrypt-later exposure. A later break of the classical signatures behind it
lets an attacker substitute keys for contacts read after the break; traffic recorded
before then stays under the sessions' post-quantum keys.

**Handles** are outside the IdentityDescriptor (Section 5.1). A handle rests on DNS or a
web host and can change at any time, so it names no key; a change or forgery of a handle
changes no identity key and no session.

**Keys a user does not hold.** A user cannot publish someone else's identity key as its
own. The key and KeyPackage records' `sigV1` is by the identity key and covers `did`, so
a record copied from another repository fails, and a succession to a key needs `sig_to`
by that key (Section 5.2).

### 14.3. Key Monitors

A monitor can deny service, replay old content and split its view. It cannot forge an
identity-key signature, and, because readers verify each record's repository proof
(Section 6.2), it cannot serve a record the DID's repository never held. Readers pin
counters, depth, version, suite and repository revision, so a replayed record is refused
by any reader that has seen a newer one. A replaced KeyPackage record is the exception, and
serves only to check a Welcome (Section 6.2). The commit that proves it may be signed by an
earlier repository signing key; a holder of that key still cannot forge the identity-key
signature on the record. A reader with no pin depends on its monitors'
honesty, and different monitors may hold different views. A transparency log would bound
split views; this document does not define one.

### 14.4. The Key Change Authority

The authority tie-breaks between a user's devices when they share the identity key. A
removed device that still holds the key can make a valid succession, but the authority
does not endorse it, so peers see a discontinuous change and give it no session secrets.

- A user who names no authority has no tie-break: a removed device that holds the key can
  make a continuous hop.
- The authority can withhold or delay an endorsement, turning a legitimate change into a
  discontinuous one; endorse a removed device's succession; or split its view. Key
  monitors observe authority records as they observe key records, so these are visible.
- A forged authority record, for example by the authority's PDS, can only flip continuity
  on a succession that both identity keys validly signed.
- The authority can't write as the user, sign a succession, or replace the current key.

### 14.5. The Classical Migration Link

The suite-0 hop is only as strong as Ed25519. These are limits of the shipping classical
system, and reasons to migrate:

- An attacker able to forge Ed25519 signatures for a declaration key can make a
  succession from it. A reader that knew only the classical key would see a continuous
  change to the attacker's post-quantum identity key.
- The classical key can't rotate while a post-quantum lineage rooted at it lasts.
- Classical keys have no time limit: a classical key stays valid for readers that have
  never seen a post-quantum record.
- A forged or stale declaration misleads only shipped clients, which is why clients
  monitor their own declarations and monitors reject stray ones (Section 7.4).
- Suite 0 names no authority, so any holder of the classical key, such as a removed
  device or an old backup, can make a valid, endorsed hop from it to a post-quantum
  identity key of its own. If it can also write the repository, the change is continuous for
  every reader that knew only the classical key.

### 14.6. Cryptographic Strength

Identity-key signatures are over SHA-256 SequenceHash digests, so they are bounded by about
128 bits of collision resistance, below ML-DSA-65's level and the MLS ciphersuite's.
Accepted for suite 1; a later suite can use a larger hash. The KEM is ML-KEM-768 alone,
not a hybrid, and signatures are ML-DSA alone.

The ML-DSA context string keeps this protocol's signatures apart from other uses of the
identity key with the empty context.

### 14.7. Replay and Reuse

The last-resort KeyPackage is used by every initiator, so a captured Welcome to it can be
sent again; Section 8 requires the recipient to discard repeats, by `group_id` for 1:1 and
by `bundle_id` for bundles. That also covers an introduction's `firstFrame`, which MLS's own
replay protection does not. Replacing the KeyPackage bounds how many Welcomes share one
init key.

Within a session, MLS binds messages to their epoch and deletes each message key once it is
used ([RFC9420] Section 9.2), so a replayed message does not decrypt. A frame is sent in one
session only, so `seq` plays no part in rejecting replays.

### 14.8. Repair

Automatic re-sending is a hazard: it would send content again without the user's
decision, possibly into a different session. Repair is always a user action, and is not
offered on account of a peer whose identity key has changed discontinuously since (Section
9.3).

### 14.9. Removal

A removed device keeps what it held until every context rotates and its access at the PDS
is revoked. In a bundle, removal completes only as each group takes up the rotated leaf.
In a 1:1 session, a member can rotate only in its turn.

A removed device also keeps the leaf keys of the KeyPackage that was current when it was
removed, and any grants it held. A Welcome it signs with those keys names a KeyPackage that
was once the user's own, and monitors are asked to serve it for 91 days after it was
replaced, and no longer (Section 6.4). Grants and standing grants authenticate nothing, so
they do not stop the device; a DID mailbox does, unless the device can sign under the
user's current identity key (Section 10.3).

If the user made a succession on removal, the KeyPackage names an earlier descriptor, and a
recipient that has read the new key record does not accept the Welcome (Section 6.2). If the
user replaced only the KeyPackage, the device can go on founding 1:1 sessions as the user
until monitors stop serving the old one. The window does not bound bundles: a device that
still holds the user's current identity key can found one with nothing else (Section 8.2).

Such a session does not end by itself, and the user does not see it. It joins the pool of
the user's cohort with that recipient (Section 8.5): accepting it makes it the recipient's
active session, and a frame in it with a `seq` above the user's keeps it so. The recipient's
later messages in the existing conversation then go to the device alone. A later succession
leaves its seat on the earlier descriptor, which an application can show as pending (Section
5.3), but does not close it. Section 11.3 therefore calls for a succession, not only a new
KeyPackage, when a device is no longer trusted.

A removed device also keeps any credential it held for fetching from the user's relay,
with which it can read the metadata of deliveries and drain entries before the user's
other devices fetch them. A relay serving several devices of one user SHOULD give each
device its own fetch credential, so that the owner can revoke a removed device's. Such a
relay is not specified here.

### 14.10. Forward Secrecy and Post-Compromise Security

Sessions take forward secrecy and post-compromise security from MLS, epoch by epoch. This
protocol limits both in these places:

- **First contact.** A Welcome is encrypted to the init key of the recipient's last-resort
  KeyPackage, which is long-lived. Until the old private keys are deleted
  (Section 6.1.3), a compromise of the recipient's device exposes every Welcome sent to
  that KeyPackage with the message it holds, and so the first epoch of every session founded
  from it. In a 1:1 session, until a member's first commit with an UpdatePath, the peer's
  commits are encrypted to the leaf key of that member's KeyPackage, with the same exposure.
- **A silent 1:1 peer.** A member commits only in its turn, and no frame is sent without
  user content (Section 9.1), so a compromised member's session heals only once both
  members have sent. A peer that stays silent blocks healing; the remedy is a new
  session.
- **Bundles.** After a seat rotates, each sender's group heals only when that sender
  copies the rotated leaf (Section 8.2, requirement 8). The bound is causal, not a time:
  nothing limits how long a sender takes.
- **Device removal.** A removed device keeps what it held until each context rotates
  (Section 14.9).
- **Unsigned 1:1 application messages.** The epoch's keys alone authenticate a 1:1
  application message (Section 8.1), so whoever holds an epoch's secrets can send frames in
  it as either member. A forged frame carries more than content: acknowledgements that mark
  lost messages delivered, grants and a standing grant that redirect or cut off replies
  (Section 10.1), and a `seq` that moves the receiver's active session (Section 8.5). With
  signed messages, a holder of one member's state could send only as that member. The
  exposure lasts until the session heals, though what was forged can have effects after that
  (next item), and a session no longer used to send never does: it stays forgeable until it
  is dropped. Neither member can prove to a third party what the other sent.
- **A forged `seq`.** Its effects outlast healing, but do not stop messages arriving. If it
  is far above the sender's own, the receiver's acknowledgements stop covering what the
  sender sends, so delivered status is wrong or stops until the sender starts a new lineage.
  Only a new session then moves the receiver's active session (Section 8.5). A forged write
  to an existing slot also outranks the sender's later writes to it (Section 9.4), so those
  are not shown, and a forged standing grant outranks its later ones (Section 10.4).

Grants and standing grants (Section 10) have neither property by design. They only admit
messages to a mailbox and forge nothing. A removed device keeps those it holds, and can
still get messages admitted to their issuers' mailboxes until they expire, at most 31
days after minting, or for a standing grant until replaced. A Welcome it sends fails to
seat its owner's current identity key if the owner has made a succession since; otherwise
Section 14.9 applies.

### 14.11. Unresolvable References

A member holds a message whose references it cannot resolve and retries; it never
rejects the message for the miss (Sections 8.3 and 8.4). It holds a message that none of its
sessions opens in the same way (Section 10.2). Whoever withholds an object, whether the
sender, a relay or a store, can therefore stall that message, and whatever in the session
depends on it, for as long as the object stays missing. This is a denial of service, not a
forgery.

A member bounds the stall in two steps:

1. After a wait of the application's choosing, it SHOULD start a new session, through the
   sender's standing grant if it holds one (Section 10.4), and keeps holding the message
   meanwhile. A message that came through the DID mailbox does not call for this while the
   member has no live session with the sender: it may have declined the Welcome, and a new
   session would tell the sender that it is there.
2. Once the absence horizon (Section 10.6) has passed since it received the message, it
   discards whatever it still holds; nothing delivered is retained longer.

Nothing else limits how much a member holds, so whoever can deliver to its mailboxes can
fill its storage for that long. The remedies are the relay's limits and a new standing grant
(Section 10.4).

### 14.12. Downgrade

Whoever controls what a reader fetches (the PDS, a monitor) could serve a key record of a
lower suite, or a record stripped to a lower format version. A reader pins the highest
suite it has seen for a DID and the highest format version in its lineage, and refuses records
below them (Section 6.2), and stripping a signature breaks the others (Section 6.1.1). A
reader with no pin has no such defence (Section 14.2). Within a session, the suites are
fixed by the group's required capabilities (Section 8.4).

## 15. Privacy Considerations

- **Published records** show that a DID uses the protocol, its contact policy, its relay
  host, and every succession the key record keeps. Under `follows` the graph is public
  anyway.
- **The authority's records** show which DIDs it serves and when they change keys.
- **Key monitors** learn every DID a user looks up, including those it is about to
  contact. A lookup of a replaced KeyPackage also shows that the user holds a Welcome from
  its owner.
- **The relay** learns the DID it serves, the grants and standing grants registered and
  when, the sender DID on DID-mailbox deliveries, which include a founder's messages until
  it is given grants, and the size, time and network address of each delivery. It does not
  learn the sender of a grant delivery except by network address and timing. A standing
  grant is long-lived, so the relay can link the deliveries made to it, and count a user's
  cohorts. Every grant has the same lifetime, so an expiry reveals nothing beyond when the
  grant was registered; batch minting (Sections 10.1, 10.4) keeps registration times from
  revealing which delivery they answer.
- **Peers** see a user's IdentityDescriptorRef in every context, which links contexts for
  them by design. The published KeyPackage is shared by every initiator until replaced,
  and a 1:1 leaf keeps its KeyPackage's credential (Section 8.1), so the 1:1 sessions
  joined through one KeyPackage present the same credential. Leaf keys differ per session
  once each leaf has changed the key it joined with.
- **Rotation.** Successions of identity keys are visible to every peer and in the
  repository. The burst of rotations after a device removal is visible by timing.
- **A member who reads but never writes** sends no grants. Its peers reach it through its
  standing grant, or through the DID mailbox if it has never written at all, and the relay
  learns more about those deliveries (see above).
- **Acknowledgements** claim that a member received frames. They ride only frames with
  user content, so they reveal no presence on their own.
- **Goal.** The protocol aims to reveal a user's network location, online status and
  device set to peers no further than the application chooses to share. The timing of
  rotations above is a known limit of that goal.

## 16. References

### 16.1. Normative References

- [RFC2119] Key words for use in RFCs to Indicate Requirement Levels.
- [RFC1123] Requirements for Internet Hosts -- Application and Support.
- [RFC8174] Ambiguity of Uppercase vs Lowercase in RFC 2119 Key Words.
- [RFC9420] The Messaging Layer Security (MLS) Protocol.
- [RFC8949] Concise Binary Object Representation (CBOR).
- [RFC8610] Concise Data Definition Language (CDDL).
- [RFC8032] Edwards-Curve Digital Signature Algorithm (EdDSA).
- [RFC8446] The Transport Layer Security (TLS) Protocol Version 1.3 (its SignatureScheme
  registry).
- [RFC7845] Ogg Encapsulation for the Opus Audio Codec.
- [FIPS204] NIST FIPS 204, Module-Lattice-Based Digital-Signature Standard, August 2024.
- [SEQUENCEHASH] C2SP, SequenceHash and SequenceMAC, v1.0.0,
  https://c2sp.org/sequencehash.
- [MLSPQ] draft-ietf-mls-pq-ciphersuites-08.
- [SLIM] draft-robert-mls-slim-01.
- [DMLS] draft-xue-distributed-mls-02.
- [ONE2ONE] One-to-one sessions,
  https://github.com/germ-network/mls-sessions/blob/278b3fe/docs/02-one-to-one.md.
- [MIMI] draft-ietf-mimi-content-10.
- [RAAE] draft-sullivan-cfrg-raae-04.
- [SEAL] draft-sullivan-seal-concrete-01.
- [ATPROTO] AT Protocol specifications (DIDs, repositories, lexicons, and
  `com.atproto.repo.applyWrites`), https://atproto.com/specs, as published on
  2026-12-18.
- [ACP] The predecessor protocol,
  https://github.com/germ-network/autonomous-comm-protocol/tree/487ec68.
- [DECLARATION] The lexicon of `com.germnetwork.declaration`,
  https://github.com/germ-network/lexicon/blob/027cf5a/lexicons/com/germnetwork/declaration.json.
- [PMR] Personal Messaging Relay,
  https://github.com/germ-network/atproto-pmr/tree/33e7329/spec.

### 16.2. Informative References

- [SESAME] Signal, The Sesame Algorithm,
  https://signal.org/docs/specifications/sesame/.
- [VC] draft-ietf-mls-virtual-clients-02.

## Appendix A. Lexicons

The draft lexicons are in [`lexicons/`](../lexicons/): `currentKey`, `keyPackage`, `bsky`
and `authority`, under `lexicon.placeholder.messaging`. [Open: the lexicon root and final
NSIDs.]

## Appendix B. Test Vectors

The vectors are in [`test-vectors/`](../test-vectors/), as JSON. Each file is a list of cases.

| File | Cases | What it pins |
|---|---|---|
| `sequence-hash.json` | 14 | the hash of a fixed input list for every SequenceHash label of Section 13.4, with empty lists and absent values (Section 4.1) |
| `identity-signatures.json` | 2 | an identity-key signature under suites 0 and 1, from a seed (Section 4.1) |
| `ed25519-speccheck.json` | 12 | edge cases of Ed25519 verification, of which only the third and fourth are valid (Section 4.1) |
| `ed25519-small-order.json` | 14 | signatures under keys of small order, all invalid (Section 4.1) |
| `identity-descriptor.json` | 6 | an IdentityDescriptor and its reference: genesis, successor and suite 0, with and without an authority (Section 5.1) |
| `succession.json` | 3 | a SuccessionProof, its message and its hash, from a genesis, a successor and a suite-0 descriptor (Section 5.2) |
| `key-record.json` | 3 | the message that a key record's `sigV1` signs, with its `versions` and `chain` inputs (Section 6.1.2) |
| `key-package-record.json` | 3 | the same for a KeyPackage record (Section 6.1.3) |
| `declaration-key.json` | 10 | the suite-0 descriptor derived from a declaration's `currentKey`, or none (Section 7.1) |
| `leaf-credential.json` | 3 | a LeafCredential and its message in each context (Section 8.4) |
| `introduction.json` | 4 | an Introduction, with and without a first frame (Section 8.6) |
| `member-index.json` | 4 | the order of a cohort's DIDs (Section 9.2) |
| `cohort-envelope.json` | 10 | a CohortEnvelope with each of its fields (Section 9.2) |
| `ack.json` | 14 | an Ack made from the frames taken, with a trimmed and a full bitmap (Section 9.3) |
| `content.json` | 15 | a Content and its MessageRef, for each body type, and each operation but a repair, which has the form of an edit (Section 9.4) |
| `attachment.json` | 3 | an Attachment and its sealed blob, of a plaintext whose byte `i` is `i mod 251`, with the digest of each prefix that ends with a segment (Section 9.5) |
| `attachment-layout.json` | 15 | where the parts of a sealed blob are, by the length of the plaintext (Section 9.5) |

**How they are made.** `generator/generate.py` writes every file but the two `ed25519-` ones
from `generator/inputs.json`. It is written from this document, not from the Swift code, and
uses other libraries for CBOR, signatures and SequenceHash. An ML-DSA signature is
randomized, so the generator keeps the one in the file as long as it verifies. The
signatures of later format versions in the record files are placeholders.
`ed25519-speccheck.json` is copied from https://github.com/novifinancial/ed25519-speccheck
(6551933), with its license beside it. `ed25519-small-order.json` is computed from the curve
equation, so that only the small-order rule rejects its canonical keys.

**How they are checked.** The Swift tests run against every file. CI runs the generator
again and fails if a file it writes changes; the two `ed25519-` files are checked by the
tests alone.

**What they do not cover.** MLS objects (KeyPackages, Welcomes, commits) and which of them are
valid; the bytes of a sealed attachment of more than 1024 segments or with a padded slot;
repository proofs and the JSON form of records; suite migration; relay requests; and the
procedures that depend on a reader's state, such as pins, continuity and the pool of
sessions.
