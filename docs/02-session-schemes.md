# Session schemes

Sessions are a primitive for establishing continuous key agreement among
a fixed set of recipients.

Other primitives will address mutable groups.

We have two session schemes:

* 1:1 sessions will be handled by a single MLS group, created by the initiator,
after which each party takes turns making path-updating commits.

* For more recipients, we use MLS Sender groups,
following the [distributed MLS draft](https://datatracker.ietf.org/doc/draft-xue-distributed-mls/),
which constructs a bundle of MLS groups. The bundle is initiated by one sender, who
creates their own sending group. Recipients construct their own send groups
derived from that initial sending group.

We require the use of pure PQ authentication and encryption. We will initially
support MLS ciphersuite `0x0021`, `MLS_192_MLKEM768_AES256GCM_SHA384_MLDSA65`,
from the [PQ ciphersuites draft](https://datatracker.ietf.org/doc/draft-ietf-mls-pq-ciphersuites/).

These schemes use the [SlimMLS draft](https://datatracker.ietf.org/doc/draft-robert-mls-slim/) to reduce the number of PQ payloads and
allow us to transmit them out of band of MLS wireformats.
