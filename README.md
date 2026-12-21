# Comm Protocol (PQ)

A protocol for establishing Post-Quantum(PQ) Authenticated,
End-to-End Encrypted (E2EE) channels for private communication with 
Messaging Layer Security (MLS).

To accomplish that this is a complementary set of protocols for
* Delegating from an atproto DID to what the user asserts is a user-controlled signing key
  * including a way to rotate that user-controlled signing key, in support of
    device set management.
* Form E2EE, peer to peer sessions between those user-controlled identities.
* Transport messages between those identities through the Internet.

## Complexity and Layering

This is a fairly complex scheme that reaches through several layers.
We do pay some cost in complexity to take identity out of the transport layer.
Here is how we structure this architecture to control complexity:

* Identity delegation
  * The atproto did delegates to one user-controlled key at a time. Other users
    only have to reason about whether trust is continuous across a key change,
    not another user's entire device set, which is opaque to them. Device sets are
    the responsibility of one user to manage and present outwardly a simple interface.
* Peer to Peer Sessions (1:1 and Group)
  * Peer to peer conversations are backed by asynchronous sessions that perform
    continuous key agreement. Key material rides alongside application-driven message
    exchange.
  * MLS incurs some operational complexity if different parties disagree
    about the validity of a commit. Particularly in the way that we use it without
    a DS to assert a canonical commit. Users author commits and expect recipients
    to successfully apply them. If the recipient can't, the session is deadlocked.
  * In our sessions, we use MLS to formalize this key exchange,
    producing sessions that terminate in a particular set of identity keys.
  * Whether these identity keys at the ends of sessions can speak for the identities
    they claim is resolved separately from session state changes such as MLS commits.
    This depends primarily on the distributed key directory we build on top of atproto.
  * We expect then, that we need to be able to cheaply regenerate sessions between users
    to resolve state inconsistency, but we try to sustain them as they are the
    foundation of continuous key agreement and the post-compromise security (PCS) it enables.
* (Future) Chat rooms
  * Not yet specified, we expect to use MLS in a wholly different way, with a centralized
  DS that corresponds to one shared mutable group state.

## Design documents

- [Identity and agents](docs/01-identity-and-agents.md)
  - [atproto as identity](docs/01a-atproto-identity.md)
    - [Key change authority](docs/01a1-atproto-authority.md)
- [Session schemes](docs/02-session-schemes.md)
  - [Session messages: envelope and content](docs/02a-session-messages.md)
  - [Session transport and addressing](docs/02b-transport-and-addressing.md)

## Specification

- [Specification (draft)](spec/comm-protocol-pq.md)

## Threat model

- [Threat model](threat-model/README.md)

## Status

Incomplete, drafting in preparation for RFC

## Out of scope

This protocol intentionally doesn't specify client or server implementations,
though some patterns are suggested or implicit.
It provides the interfaces for users to communicate with each other.

## Authorship
READMEs and prose such as docs are directly authored by humans. 
LLMs may be used for formatting and generating pseudocode/schema. 

Code and specs may be llm-generated.
