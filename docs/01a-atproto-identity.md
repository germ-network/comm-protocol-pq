# atproto key directory 

The first identity type is an [atproto did](https://atproto.com/specs/did).
We can use authenticated publishing to construct a decentralized key directory.

This is motivated by our threat model. How does a durable, long-lived
identity (the DiD) with keys held in escrow, delegate to keys held by users?

We do this by having the user's PDS publish keys, then using independent
key monitors assemble a view of the distributed key directory. Monitors can't
issue keys. Monitors protect against the PDS maliciously issuing keys.

## Lexicon records 

We have several functional needs that reside in different records 

(lexicon root tbd - lexicon.placeholder for now)
### Current Key

`lexicon.placeholder.messaging.currentKey`
The decentralized key directory requires the PDS to publish a record that asserts the DiD's current messaging key. 
The identity key record also asserts the predecessor, if any.

The IdentityDescriptor optionally names an authority that tie-breaks device set changes, 
as explained in [01a1](01a1-atproto-authority.md).

### Inbox Settings
We want to be able to specify many different kinds of permission to contact.
These records sit under the root.

E.g.
`lexicon.placeholder.messaging.bsky` names a lexicon that specifies an open enum
whose first defined value is `follows`.

### Last Resort KeyPackage
`lexicon.placeholder.messaging.keyPackage`
Is a way for the current key to publish a last-resort keypackage.
This record also designates the relay host that transport messages should
be sent to for this user.

## Key Monitors

The PDS's ability to issue delegate keys, and possibly split view requesters
of those keys, is a powerful capability - like CA's in web authentication.

We mitigate this capability by never depending on keys fetched directly from
the PDS.

A key monitor is an independent service, that consumes the atproto Jetstream
and maintains a view of the key directory over time. It cannot issue keys itself,
so its role is limited to serving as the authority of the current snapshot
of the distributed key directory. 

Similarly, it can also hedge against Key Change Authority (KCA) split viewing by serving
as the authority on KCA records.

The key monitor is a natural place to add a transparency log.

# Operational Discussion

Unlike our sessions, which are intended to be a very self-contained
distributed state machine for continuous group key agreement, the key directory,
and supporting machinery like key monitors and key change authorities
is a very dynamic architecture. How do we make sense of this as a user or
application developer?

* atproto is the final authority for who speaks for a DID
  * did resolution (PLC or did:web) tells you which signing keys speak for the did,
    and the repo in the PDS (+ relay machinery) say what records are currently 
    published in the repo
  * The messaging keys that the DID delegates to do not trump the PDS publishing
    a newer key for the DiD.
    * This is a double-edged sword. It is a mechanism for hijack, but also for a
      user to legitimately recover from a loss of state.
    * A key that *used* to be a delegate of a DID is hypothetically interesting,
      but the cryptographic strength of that binding degrades over time.
      We aren't able to make use of this property today.
  * Succession and authority are mechanisms by independent entities 
    (the holder of the private key, and some account system) to endorse a key
    rotation to be a continuous transfer of trust. The succession half implies
    the successor has access to the same cryptographic state (e.g. agent keys).
    * This has a practical impact on our use of sessions. Sessions themselves
      can advance the identity keys at each end. A leaf in a session represents the DID so long as: 
      * the identity key presented by the leaf in the current epoch matches the
        current identity key of the DID
      * The history of identity keys for that leaf is a subset of the lineage of the current identity key of the DID 
    * This lets us keep sessions alive as long as we're able to continue a lineage,
      but if it's ever broken, we discard the sessions and mint new ones with the
      current delegate.
  * In session-backed conversations - because atproto is the final authority,
    we automatically cycle to the newest identity key the DID delegates to. We have further safeguards for this. 
  * Groups (backed by a single MLS group) are not so easily recycled. You practically can't tear down a group every time someone reinstalls their app.
    In MLS a new member who doesn't have access to previous cryptographic state
    has to be added as a new leaf; they can't just replace a leaf. We can defer
    to application policy if users who cross a trust boundary are automatically
    re-added, or require e.g. admin approval.

## Operational Goals
* Facilitate continuous group key agreement (keep sessions alive as long as possible)
* Authenticate the ends of conversations by the account they claim
* Prevent and spotlight dishonest behavior

Synced device sets and identity key rotation allows us to keep sessions active
as long as users are able to recover some key state.

The key monitor and future key transparency deter misbehavior by parties
that can deviate from honest user actions.

Any remaining discontinuous key changes surface to the user to map to their 
external context about other parties, or as application or user choices in large
groups.

### Succession
Supporting our operational ability to rotate public identitity keys while 
maintaining an active CGKA session, we introduce the notion of succession.

When a fixed account such as a DID publishes a new identity key, that
transition is honored, but treated as continuous or discontinuous.

A continuous transition implies that the underlying trust set remained the same.
A transition from identity key A to identity key B is continuous if:
  * the identity keys share a lineage
  * identity key B has incremented the depth by 1
  * the record for identity key B contains a valid succession proof from A to B, signed by both keys
  * if identity key A named an authority, that authority has also published the hash of this proof

When rotating identity keys, the user should first post their new identity key.
Sessions then lazily update their own identity keys when they are able to.

### Migrating from the shipping classical key directory

This protocol's [predecessor](https://github.com/germ-network/autonomous-comm-protocol)
published an Ed25519 key in a monolithic record in `com.germnetwork.declaration`.

During the transition period, clients will publish both classical
keys to the classical key directory and PQ keys to the PQ directory.

We use the succession mechanism to establish continuity between the
classical and PQ key during the transition.

We treat the classical key as an identity key of suite 0. A suite-0 identity serves only
as a lineage root and as the `from` of the one succession hop to the first
post-quantum identity key. Its key also keeps signing the classical directory's records 
while the transition lasts, and is used for nothing else in this protocol. The
suite-0 identity key outlives the transition as the root of its lineage.

During this transition, the first post-quantum identity key names the
classical identity key as its lineage root. 

#### Constructing the Suite 0 identity descriptor
We derive the suite-0 identity key from the declaration contents.

Given the DID `d` and its `com.germnetwork.declaration` record `R`:

* `R.currentKey` MUST be 33 bytes whose first byte is `0x03` (Ed25519, in the
  predecessor's typed-key encoding). Otherwise, R does not contain a valid key.
* The identity key is: 

  ```
  IdentityDescriptor = { suite: 0,
               key: [0x0807, pk],   ; TLS SignatureScheme ed25519; pk: the 32 bytes after the type byte
               claim: [atproto, d],
               lineage: null, depth: 0, authority: null }
  ```

  and its `IdentityDescriptorRef` is computed as in 01, with suite 0's hash, SHA-256. 
* Only the key in the latest revision of `R` counts.
* The first post-quantum identity key has `lineage` = this `IdentityDescriptorRef` and `depth` 1.
  Its hop is an ordinary `SuccessionProof` with `from` = this `IdentityDescriptorRef`;
  `sig_from` is a pure Ed25519 signature (RFC 8032) over
  `utf8("comm-protocol/suite0-sign/1") || Hash("comm-protocol/succession/1", from, to)`, hashed with suite 0's SHA-256. The prefix separates it from the predecessor's own signatures with this key.
  A reader verifies it with the key from `R`.
* A suite-0 identity key has no successor other than this one, and is only constructed by derivation from the classical directory.

Classical keys are only valid if
* no PQ key has ever been published, or
* the current PQ key's lineage starts from this classical key, with a valid succession.

If a PQ key is published, we default to the PQ inbox policy
and ignore the classical inbox setting.

While shipped clients aren't aware of the PQ key directory, they
do depend on a key monitor. The key monitor applies this policy to its view of the
distributed key directory, so shipped clients never see a classical key it rejects.
