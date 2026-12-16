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
The decentralized key directory requires the PDS to publish a record that asserts the DiD's current messaging key. The identity key object already
asserts the predecessor, if any.

On atproto, this also specifies an optional additional authority to tie-break
device set changes, as explained in 01a1

### Inbox Settings
We want to be able to specify many different kinds of permission to contact.
These records sit under the root.

E.g.
`lexicon.placeholder.messaging.bsky` names a lexicon that specifies an open enum
of close, follows, or open.

### Last Resort KeyPackage
`lexicon.placeholder.messaging.bsky.keypackage`
Is a way for the current key to publish a last-resort keypackage.
This record also designates the domain that transport messages should
be sent to for this user.

