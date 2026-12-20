# Identity and Agents

The central idea is that identities are represented by two layers of signing keys:
- **Identities** represent a user-facing concept, such as an atproto DID.
  An identity speaks through one **Identity Key** at a time; that binding
  is transmitted in an Identity Descriptor object.
- Identity Keys delegate to **Agent Keys** for functional purposes.
  - An agent may accept incoming messages from multiple invitees
  - An agent may be created for communications with one particular remote party

## Protocol suites

The suite is an 16-bit unsigned integer version that specifies 
* the hash algorithm we use throughout the protocol
* the identity-key algorithms a client must be able to verify
* the kinds of claim a client must support

Within a suite, the encoding and domain-separation labels are frozen

Every `Hash(label, ...)` in
this doc is C2SP SequenceHash: the label as its customization string, then a fixed list
of inputs, framed so input boundaries can't be confused.

Suite 0 is the shipping classical suite: SHA-256, Ed25519 identity keys.
  * A suite-0 identity key is only ever derived from a classical key published in
    `com.germnetwork.declaration` (see [01a](01a-atproto-identity.md)). It serves only as a
    lineage root and as the `from` of one succession hop.

Suite 1 uses SHA-256, ML-DSA-65 signing keys.

This does not prescribe the MLS ciphersuite, which is negotiated
independently and may be upgraded independently of the protocol suite.

## IdentityDescriptor and IdentityDescriptorRef
The IdentityDescriptor object binds the identity key to
* suite: 
* claim: what kind of identity it binds to (e.g. atproto)
  * The initial claim type is atproto, whose subject is a did.
* lineage: the `IdentityDescriptorRef` of the root of the lineage chain (empty if this is the first) 
* depth: the ordering in an unbroken chain of succession
* authority: if present, to break ties among multiple devices, a did that must endorse a succession

```
IdentityDescriptor    = { suite, key: [alg, pk], claim: [claim_tag, subject],
                lineage: IdentityDescriptorRef | null, depth, authority : DID | null }
IdentityDescriptorRef = suite ‖ Hash("comm-protocol/identity-descriptor/1", suite, claim_tag, subject, alg, pk,
                           lineage, depth, authority)
```

An IdentityDescriptorRef is a compact sequencehash over the IdentityDescriptor object.
Every signature the identity key makes also covers its own `IdentityDescriptorRef`. 

## Lineage and succession

A single key identifies one domain of user-defined trust. We can extend this
domain by handing off to a new key - e.g. on a schedule, or after a device is removed.

A lineage is a chain of such keys with an unbroken series of successions.
We index keys to prevent replay or reuse.

So the first identity key in a lineage is a genesis, 
with no `lineage` and a `depth` of 0.
Every successive key refers to the genesis `IdentityDescriptorRef` and
increments the depth.

A succession is then a pair of signatures by both keys:
```
SuccessionProof = { from: IdentityDescriptorRef, to: IdentityDescriptorRef, sig_from, sig_to }
                  both signatures over Hash("comm-protocol/succession/1", from, to)
```

Multiple such proofs can be valid; so it's a necessary but not sufficient to
establish a linking.

## Bidirectional binding
This format establishes a claim, the target of the claim is responsible for
endorsing it. In endorsing it, it must also establish an order, for which
the presence of the lineage proof establishes continuity with the previous key.

E.g. in atproto, publishing the keys 

## Agents

User-facing identities are not messageable. Identity keys delegate down a layer
to an **agent** key for functional purposes. An Identity Key can have multiple
delegate agents. Every agent is bound immutably to an identity key.

When bridging down to MLS, the agent key is the leaf signing key for that user.
We can establish bidirectional signing of the delegation by using a credential
that includes the IdentityDescriptorRef, and a signature by the identity key over the leaf 
signing key.

```
LeafCredential = { identityDescriptor: IdentityDescriptorRef, context, sig_alg,
                   sig: identity key over
                        Hash("comm-protocol/leaf-credential/1", IdentityDescriptorRef, context, sig_alg, leaf_signature_key) }
```

This credential, in turn, is covered by the leaf signing key's signature.

This is a pretty large object, with a PQ public key and a PQ signature, so in
practice we'll swap it out with a hash using the slimMLS draft.

## Contexts

The context field establishes what the agent is for and limits the uses of that
agent.

```
Context = 2p_mls(group_id)     a 1:1 conversation
        | bundle(bundle_id)       a group conversation built from sending groups
        | prejoin(topic?)                 the published KeyPackage
```

## Identity Key validity

We structure our protocol so that credential validity is a deterministic check,
independent of external factors like wall clock.
This helps keeps groups
from splitting cryptographically and ensures distributed members derive the same
state.

The binding of these identity keys to, e.g. the account it claims, is mutable.
This allows clients to derive, e.g. "I approve that this commit applies and is
valid but, I cannot verify the binding between some resulting identity keys and 
their claimed identity".

In verifying a leaf, a member resolves the `IdentityDescriptorRef`, verifying 
* the IdentityDescriptor's hash
* the  suite, key alg and claim are consistent with the group
* The `IdentityDescriptor` struct contents are allowed by the group 
* The identity key's signature on the credential verifies
* The credential names the leaf's signature key and group's sig_alg
* The context is this conversation, or `prejoin` on a leaf that has never been replaced.
* there are not two leaves for the same account

When a leaf is replaced, the new credential must
* be for the same claim
* be for the same context, or moves from prejoin to this conversation, with
  a fresh leaf key

If the identity key changes, the new identity key is in the same lineage at a strictly 
greater depth. An equal or lower depth would roll the leaf back to an older key

If we lose access to the identity key and have to perform a noncontinuous
reset, we're likely to lose access to the agent key too. So in a replacement,
the identity key must be in the same lineage.

A group checks only lineage and depth; the succession proof applies externally
to the validity of the continuity of a key in its claim.
The application separately decides if the resulting seats speak for the claimed
account at that time.
