# Session transport and addressing

Our sessions all use header encryption so the outer message is just an
AEAD ciphertext. These ciphertexts need to be routed somewhere.

Our metadata privacy story relies on exchanging transport addresses
within sessions; we call this a **grant** as it's permission for a specified
mailbox.

We still need to be able to start a session. We have two mechanisms to do so.

**DID Mailbox**
If you grant permission to some people (e.g. with a bsky inbox setting of `follows`) ,
then your [mailbox operator](https://github.com/germ-network/atproto-pmr/tree/main/spec)
can operate authenticated mailboxes for each DID, applying the policy you
posted.

**Standing Grant**
Users that have exchanged messages in the past can bypass the DID Mailbox 
with a **standing grant**. 

# Mailboxes

## Grants
A grant is a 32-byte symmetric key, a hostname, and an expiry. We treat
the expiry as static. Our reference implementation mints them at the receiving
server.

The hostname identifies
the server where the message should be addressed to. HMAC'ing a fixed string
with the key generates the address at that host,
and deliveries to the mailbox are authenticated by an HMAC over the message ciphertext and a server-issued nonce.

We attach grants to messages, including the introduction message. Message exchange expands the pool of
grants available to exchange messages. If all the grants expire, we can still
use a standing grant to reconnect.

## DID Mailboxes
Users who haven't yet exchanged grants can send messages through a
DID-authenticated mailbox. The authentication is against the 
current identity key for the sender.


## Standing Grants
A standing grant is just a 32-byte symmetric key. 
The sender should use the host identified by the recipient's last-resort
keyPackage record, then proceed as with grants.

Users send a standing grant in their first introduction.
We send another one when needed, e.g. after a discontinuous
transition on the other party.

Recipients only keep the latest standing grant from the other
party.
