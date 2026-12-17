# Comm Protocol (PQ) threat model

Comm Protocol is designed for end to end encrypted communications between
people within an architecture where
* each person has a set of computers they trust to compose and receive communications
* people employ the services of weakly trusted persistent entities to route
ciphertexts to other people (the Internet)
* different people make independent choices of software and services

A user's choice of software and services is responsible to that user alone,
but is still within the threat model for that user and everyone that
they converse with.

Germ aims to protect confidentiality, authenticity, and metadata of these communications.
This doc is split among those assurances 

## Confidentiality
**Messages are end to end encrypted if and only if only the sender and intended recipient(s) can
access them**

| Adversary | Capabilities |
|---|---|
| Local | Could gain access to a user's device(s) |
| Network | Can gain access to messages in transit |
| Application | Can mishandle plaintext it is entrusted with |

Encryption must provide users the assurance that a network adversary cannot
decrypt messages in transit, unless they also compromise the keys used to
decrypt those messages. Those keys may be resident on the sender and or
receiver's devices

Forward Secrecy (FS) and Post-Compromise Security (PCS) limit the damage that a local
attacker can do by bounding their capability in time. By destroying keys,
one can achieve Forward Secrecy if those keys cannot be derived again, e.g.
from a future local compromise.

If one is able to lock out a local attacker, one can achieve PCS by
generating new keys that the attacker did not have access to, and encrypting
communications that require access to those new keys to decrypt. 

Messaging Layer Security provides mechanisms to continuously re-key for FS and PCS

### In scope
Applications are responsible to their user for protecting access to decrypted
plaintext. For example, applications may locally show a notification through
the operating system if the user expects to be interrupted with message content
when it arrives. The operating system is then responsible to the user for
protecting the information delegated to it.

### Not in scope
Users intentionally re-sharing communication content beyond the
intended audience. User A's software cannot be counted on to protect another user
B against user A.

## Authenticity
What is in scope here is that Alice and Bob authenticate each other with their
atproto identities.

The goal of the system is that users Alice and Bob agree that the ends of
E2EE terminate within each other's trusted computing set. We do this by
leveraging atproto as an authenticated self-publishing broadcast.

Alice and Bob rely on [key monitors](https://mark-germ.leaflet.pub/3n2ky2uhwec2b) to provide this assurance.

| Adversary | Capabilities |
|---|---|
| did authority (e.g. PLC or did:web host) | Can dishonestly serve did documents  |
| DNS | Can cause handles to fail to verify |
| PDS | Can sign atproto content, including did documents and keys as the user |
| User | Can post arbitrary content, e.g. keys they don't control |
| Key Monitor | Can falsify its view of the atproto key directory |
| Key Change Authority| Can endorse a removed device's succession, or withhold a legitimate endorsement | 

Most of these parties can also split view; that is, serve different content
to different requesters.

Authenticated content limits the impact
* PLC can only deny service or replay old content, it cannot generate valid signatures for users' did docs. A did:web has weaker protections against forgery.
* DNS can only interrupt the handle -> did association. (Separately, it can deny service for domains hosting other parties)
* The PDS is the most powerful, as it holds the atproto signing keys. This architecture is intended to mitigate misbehavior by the PDS by ensuring the user
is alerted if the PDS issues keys the user didn't expect
* Users, too can post arbitrary content, but we ensure that the long term identity key published in atproto endorses the did that delegates to it.
* The key monitor, like the did authority, can deny service or replay signed content, but cannot itself issue keys.

A ledger or transparency log would help bolster security against did authority or key monitor misbehavior.

### atproto and Key Change Authority

The key change authority is an additional safeguard against continuing sessions
with a compromised device.
Ordinarily, if a user has devices A and B with shared secrets, other people
have to reason about which of A or B are the rightful successor.

With atproto, then A and B race to lock out the other from the atproto credential.
As discussed in 01a, atproto is the final authority for who speaks for a DID,
neither an identity key nor the KCA can supercede that.

The KCA has the narrow role of endorsing that A is the rightful owner of the
set that was previously A + B, locking out other users from, e.g. continuing
existing CGKA sessions with B.

## Metadata

This is the most complex area as we have two simple principles but a dynamic
boundary.

1. Each party should only possess the minimum knowledge to perform their role. E.g. we can use OHTTP to encrypt metadata that intermediates don't need.
2. Parties may have asymmetric responsibilities. I may rely on my service
to hide information about me from other parties.

We are interested in protecting the activity between users 
(e.g. who they communicate with, when, and how much), and of individual users
as well (where they are, when they're online)

### Users
Especially as users in an interoperable network cannot rely on other
people's software to hide information about them, the protocol must take care
to not implicitly reveal information about users to each other.

This includes network (and by implication physical) locations, whether a user
is online, and what devices they are currently using.
Application layer features may intentionally communicate these attributes,
but it is hazardous for the protocol to unintentionally reveal them

### Network adversaries

Network adversaries can be assumed to have, pessimistically,
a complete picture of Internet transport metadata.

Under this threat model, we first want to limit the transmitted metadata
on messages in transit - e.g. sender and recipient identities.

It's inherently difficult for a low-latency medium to limit the association
between a message in flight and its destination, particularly if the final hop
to device is over a persistent push channel.

Individual users may apply a personal tradeoff between latency and privacy in
routing their messages.
