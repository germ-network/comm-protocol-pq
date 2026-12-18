# Comm Protocol (PQ): Specification

Status: skeleton. Sections marked *TBD* are not yet written. Where this text and the
design documents in [`docs/`](../docs/) disagree, the design documents describe intent
and this document is to be corrected.

## Abstract

*TBD.*

## 1. Introduction

*TBD.* Scope, goals and non-goals. Rationale: [README](../README.md).

## 2. Conventions and Terminology

The key words "MUST", "MUST NOT", "REQUIRED", "SHALL", "SHALL NOT", "SHOULD",
"SHOULD NOT", "RECOMMENDED", "NOT RECOMMENDED", "MAY", and "OPTIONAL" in this document
are to be interpreted as described in BCP 14 [RFC2119] [RFC8174] when, and only when,
they appear in all capitals, as shown here.

*TBD.* Definitions, each given once: identity, agent, lineage, depth, succession,
continuous and discontinuous change, authority, key monitor, cohort, session, sending
group, frame, stream, slot, write, thread.

## 3. Protocol Overview

*TBD.* The layers and how they fit together.

## 4. Protocol Suites

*TBD.* Suite registry, the hash each suite fixes, and the verify-only suite 0.
Rationale: [01](../docs/01-identity-and-agents.md).

## 5. Identities

### 5.1. Identity and IdentityRef

*TBD.* Encoding, hash inputs and their framing.

### 5.2. Lineage and Succession

*TBD.* `SuccessionProof`, its signature input, and verification steps.

### 5.3. Continuity

*TBD.* When a change is continuous, and what a receiver does in each case.

## 6. The atproto Key Directory

Rationale: [01a](../docs/01a-atproto-identity.md),
[01a1](../docs/01a1-atproto-authority.md).

### 6.1. Records

*TBD.* Current key, KeyPackage, inbox settings, authority. Atomic writes.

### 6.2. Reading the Directory

*TBD.* Resolution, validation steps, and what to do on failure.

### 6.3. Key Change Authority

*TBD.*

### 6.4. Key Monitors

*TBD.*

## 7. Migration from the Classical Directory

*TBD.* Deriving the suite-0 identity, the transition period, dual publishing, validity
of classical keys, and the monitor's role.

## 8. Sessions

Rationale: [02](../docs/02-session-schemes.md).

### 8.1. One-to-one Sessions

*TBD.*

### 8.2. Sending Groups

*TBD.*

### 8.3. Ciphersuite and SlimMLS

*TBD.*

## 9. Cohort Messages

Rationale: [02a](../docs/02a-session-messages.md).

### 9.1. Message Layers

*TBD.*

### 9.2. Cohort Envelope

*TBD.* Encoding, `seq`, threads.

### 9.3. Acknowledgement and Confirmation

*TBD.* Sender and receiver procedures, the window, lineage changes.

### 9.4. Content, Slots and Writes

*TBD.* `Content`, `MessageRef`, `sentAt`, `replaces`, edits, reactions, repair.

### 9.5. Attachments

*TBD.* Sealing, key derivation, storage and fetch.

## 10. Transport and Addressing

*TBD.*

## 11. Rotation and Device Changes

*TBD.*

## 12. Extensibility

*TBD.* Unknown keys, new suites, claim tags and content types.

## 13. IANA Considerations

*TBD.* Registries for protocol suites, claim tags, content types and labels, with their
registration policies. Identity-key algorithms use the MLS SignatureScheme registry.

## 14. Security Considerations

*TBD.* Map the [threat model](../threat-model/README.md) onto each mechanism, including
the classical-strength migration link and the limits of the classical directory.

## 15. Privacy Considerations

*TBD.* What each record, relay and monitor learns.

## 16. References

### 16.1. Normative References

- [RFC2119] Key words for use in RFCs to Indicate Requirement Levels.
- [RFC8174] Ambiguity of Uppercase vs Lowercase in RFC 2119 Key Words.
- [RFC9420] The Messaging Layer Security (MLS) Protocol.
- *TBD, with pinned versions:* MLS PQ ciphersuites, SlimMLS, distributed MLS, MIMI
  content, atproto specifications, C2SP SequenceHash, RFC 8949 (CBOR), RFC 8610 (CDDL).

### 16.2. Informative References

*TBD.*

## Appendix A. Lexicons

The draft lexicons are in [`lexicons/`](../lexicons/). *TBD:* final NSIDs.

## Appendix B. Test Vectors

*TBD.* IdentityRef, SuccessionProof, proof hash, suite-0 derivation, MessageRef, cohort
envelope.
