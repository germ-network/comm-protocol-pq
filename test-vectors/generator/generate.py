"""Writes the test vectors of Comm Protocol (PQ), one JSON file per area, from inputs.json.

Section numbers are those of comm-protocol-pq.md. This script is written from that text alone,
not from the Swift code, so that a misreading in one shows as a difference. It doesn't write
the ed25519-*.json files.

Needs requirements.txt, and https://github.com/trailofbits/sequencehash-py at the commit that
.github/workflows/ci.yml names on PYTHONPATH.
"""

import json
from functools import cache
from pathlib import Path

import cbor2
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.asymmetric.mldsa import MLDSA65PrivateKey
from sequencehash import SequenceHash

HERE = Path(__file__).resolve().parent
OUT = HERE.parent
INPUTS = json.loads((HERE / "inputs.json").read_text(encoding="utf-8"))

SUITE_HASH = {0: "sha256", 1: "sha256"}  # Section 4
SUITE_SCHEME = {0: 0x0807, 1: 0x0905}
CLAIM_ATPROTO = 1
CONTEXT_TAG = {"2p_mls": 1, "bundle": 2, "prejoin": 3}  # Section 13.5
MLDSA_CONTEXT = b"comm-protocol/1"
SUITE_0_PREFIX = b"comm-protocol/suite0-sign/1"
NSID = "lexicon.placeholder.messaging."
ACK_WINDOW = 1024  # Section 9.3
CONTENT_HASH = 1  # Section 9.4: fixed by the content format, not by the sender's suite


def u16(value):
    return value.to_bytes(2, "big")


def u64(value):
    return value.to_bytes(8, "big")


def unhex(text):
    return None if text is None else bytes.fromhex(text)


def pick(case, *names):
    return {name: case[name] for name in names}


def cbor(value):
    """The encoding of a value that holds no map; None means null."""
    return cbor2.dumps(value)


def optional(value):
    return None if value is None else cbor(value)


def cbor_map(entries):
    """A map from integer keys to encoded values; an entry that is None is absent.

    cbor2's canonical mode sorts shorter keys first, which RFC 8949 Section 4.2.1 does not.
    """
    encoded = sorted((cbor(key), value) for key, value in entries.items() if value is not None)
    head = bytearray(cbor(len(encoded)))
    head[0] |= 5 << 5
    return bytes(head) + b"".join(key + value for key, value in encoded)


def sequence_hash(suite, label, *inputs):
    state = SequenceHash.new(SUITE_HASH[suite])
    for item in inputs:
        state.add(item)
    return state.result_with_customizer(label.encode())


def private_key(suite, seed):
    kind = Ed25519PrivateKey.from_private_bytes if suite == 0 else MLDSA65PrivateKey.from_seed_bytes
    return kind(unhex(seed))


def sign(key, message, area, fields, read):
    """Signs M (Section 4.1).

    An ML-DSA signature is random, so the one `read` finds in the existing output case with
    these fields is kept while it verifies.
    """
    if isinstance(key, Ed25519PrivateKey):
        return key.sign(SUITE_0_PREFIX + message)
    try:
        cases = json.loads((OUT / f"{area}.json").read_text(encoding="utf-8"))
        existing = read(next(case for case in cases if pick(case, *fields) == fields))
        key.public_key().verify(existing, message, MLDSA_CONTEXT)
        return existing
    except Exception:  # absent, or damaged in whatever way
        return key.sign(message, MLDSA_CONTEXT)


def encode_identity(suite, public_key, did, lineage, depth, authority):
    """The encoded IdentityDescriptor and its reference (Section 5.1)."""
    scheme = SUITE_SCHEME[suite]
    encoded = cbor_map({
        1: cbor(suite), 2: cbor([scheme, public_key]), 3: cbor([CLAIM_ATPROTO, did.encode()]),
        4: cbor(lineage), 5: cbor(depth), 6: cbor(authority)})
    return encoded, u16(suite) + sequence_hash(
        suite, "comm-protocol/identity-descriptor/1", u16(suite), u16(CLAIM_ATPROTO), did.encode(),
        u16(scheme), public_key, lineage or b"", u64(depth), (authority or "").encode())


@cache
def descriptor(name):
    case = next(d for d in INPUTS["descriptors"] if d["name"] == name)
    key = private_key(case["suite"], case["seed"])
    public_key = key.public_key().public_bytes_raw()
    lineage = descriptor(case["lineage"])["reference"] if case["lineage"] else None
    encoded, reference = encode_identity(
        case["suite"], public_key, case["did"], lineage, case["depth"], case["authority"])
    return case | {"key": key, "scheme": SUITE_SCHEME[case["suite"]], "publicKey": public_key,
                   "lineage": lineage, "encoded": encoded, "reference": reference}


def identity_descriptor():
    return [pick(descriptor(name), "name", "suite", "scheme", "publicKey", "did", "lineage",
                 "depth", "authority", "encoded", "reference")
            for name in INPUTS["identity-descriptor"]]


def declaration_key():
    cases = []
    for case in INPUTS["declaration-key"]:
        current_key = unhex(case["currentKey"])
        encoded = reference = None
        if len(current_key) == 33 and current_key[0] == 0x03:  # Section 7.1
            encoded, reference = encode_identity(0, current_key[1:], case["did"], None, 0, None)
        cases.append(case | {"descriptor": encoded, "reference": reference})
    return cases


def succession():
    cases = []
    for case in INPUTS["succession"]:
        old, new = descriptor(case["from"]), descriptor(case["to"])
        # Section 5.2: each signer hashes with its own suite. One `message` serves both only
        # because the hash of every suite here is SHA-256.
        assert SUITE_HASH[old["suite"]] == SUITE_HASH[new["suite"]]
        message = sequence_hash(
            old["suite"], "comm-protocol/succession/1", old["reference"], new["reference"])
        signatures = {
            field: cbor(sign(signer["key"], message, "succession", pick(case, "name"),
                             lambda c: cbor2.loads(unhex(c["encoded"]))[field]))
            for field, signer in ((3, old), (4, new))}
        proof = cbor_map({1: cbor(old["reference"]), 2: cbor(new["reference"])} | signatures)
        cases.append({
            "name": case["name"],
            "fromSeed": old["seed"], "fromDescriptor": old["encoded"],
            "toSeed": new["seed"], "toDescriptor": new["encoded"],
            "message": message, "encoded": proof,
            "proofHash": sequence_hash(old["suite"], "comm-protocol/succession-proof/1", proof),
        })
    return cases


def sign_record(area, case, collection, *fields):
    """The signatures, versions_input and M of a record (Sections 6.1.1 to 6.1.3)."""
    identity = descriptor(case["descriptor"])
    suite = identity["suite"]
    versions = sorted([1, *case["laterVersions"]])
    versions_input = sequence_hash(suite, "comm-protocol/versions/1", *map(u16, versions))
    message = sequence_hash(
        suite, f"comm-protocol/{area}/1", versions_input, identity["reference"], *fields,
        (NSID + collection).encode(), str(suite).encode())
    signatures = {str(version): b"\0" for version in versions}
    signatures["1"] = sign(identity["key"], message, area, pick(case, "name"),
                           lambda c: unhex(c["signatures"]["1"]))
    return signatures, versions_input, message


def key_record(successions):
    hops = {case["name"]: case for case in successions}
    cases = []
    for case in INPUTS["key-record"]:
        identity = descriptor(case["descriptor"])
        carried = [hops[name] for name in case["succession"]]
        chain = sequence_hash(identity["suite"], "comm-protocol/succession-chain/1",
                              *(hop["encoded"] for hop in carried))
        signatures, versions_input, message = sign_record(
            "key-record", case, "currentKey", chain, case["did"].encode(), u64(case["counter"]))
        cases.append({
            "name": case["name"],
            "identityDescriptor": identity["encoded"],
            "succession": [
                {"from": hop["fromDescriptor"], "proof": hop["encoded"]} for hop in carried],
            **pick(case, "did", "counter"),
            "signatures": signatures, "versionsInput": versions_input,
            "chain": chain, "message": message,
        })
    return cases


def key_package_record():
    cases = []
    for case in INPUTS["key-package-record"]:
        signatures, versions_input, message = sign_record(
            "key-package-record", case, "keyPackage", unhex(case["slimKeyPackageRef"]),
            case["relay"].encode(), u64(case["counter"]), case["repository"].encode())
        cases.append({
            **pick(case, "name", "repository"),
            "identityDescriptor": descriptor(case["descriptor"])["encoded"],
            **pick(case, "slimKeyPackageRef", "relay", "counter"),
            "signatures": signatures, "versionsInput": versions_input, "message": message,
        })
    return cases


def leaf_credential():
    cases = []
    for case in INPUTS["leaf-credential"]:
        identity = descriptor(case["descriptor"])
        tag, value = CONTEXT_TAG[case["context"]], unhex(case["contextValue"])
        message = sequence_hash(
            identity["suite"], "comm-protocol/leaf-credential/1", identity["reference"], u16(tag),
            value, u16(case["leafKeyScheme"]), unhex(case["leafKey"]))
        signature = sign(identity["key"], message, "leaf-credential", pick(case, "name"),
                         lambda c: cbor2.loads(unhex(c["encoded"]))[4])
        cases.append({
            "name": case["name"], "seed": identity["seed"], "descriptor": identity["encoded"],
            "contextTag": tag,
            **pick(case, "contextValue", "leafKeyScheme", "leafKey"),
            "message": message,
            "encoded": cbor_map({
                1: cbor(identity["reference"]), 2: cbor([tag, value]),
                3: cbor(case["leafKeyScheme"]), 4: cbor(signature)}),
        })
    return cases


def by_member_index(dids):
    return sorted(dids, key=str.encode)  # Section 9.2


def member_index():
    return [case | {"members": by_member_index(case["dids"])} for case in INPUTS["member-index"]]


def encode_ack(high, bitmap):
    return cbor_map({1: cbor(high), 2: optional(bitmap)})


def ack():
    cases = []
    for case in INPUTS["ack"]:
        high = max(last for _, last in case["taken"])
        bits = bytearray(ACK_WINDOW // 8)
        for i in range(min(ACK_WINDOW, high - 1)):  # a stream starts at 1, so 0 is never missing
            if not any(first <= high - 1 - i <= last for first, last in case["taken"]):
                bits[i // 8] |= 0x80 >> i % 8
        bitmap = bytes(bits).rstrip(b"\0") or None
        cases.append(case | {
            "high": high, "bitmap": bitmap, "encoded": encode_ack(high, bitmap)})
    return cases


def encode_supply(grants):
    """Groups grants by host, then expiry, each in order of first appearance (Section 10.1)."""
    hosts = {}
    for grant in grants:
        expiries = hosts.setdefault(grant["host"], {})
        expiries.setdefault(grant["expiry"], []).append(unhex(grant["key"]))
    return cbor([[host, [[expiry, keys] for expiry, keys in expiries.items()]]
                 for host, expiries in hosts.items()])


def encode_content(case):
    """Section 9.4; `inReplyTo` and `replaces` are references here."""
    unknown = {level: {int(key): unhex(value) for key, value in entries.items()}
               for level, entries in case.get("unknownKeys", {}).items()}
    external, params = case.get("external"), case.get("params")
    if external is not None:
        names = ["sealHeader", "ciphertextDigest", "plaintextDigest"]
        external = cbor_map({
            **{key: cbor(unhex(external[name])) for key, name in enumerate(names, 1)},
            4: cbor(external["plaintextLength"]), 5: cbor(unhex(external["contentKey"])),
            **unknown.get("external", {})})
    if params is not None:
        checkpoints = [[c["segment"], unhex(c["prefixDigest"])] for c in params["checkpoints"]]
        params = cbor_map({
            1: cbor(params["durationMs"]), 2: optional(checkpoints or None),
            **unknown.get("params", {})})
    body = cbor_map({
        1: cbor(case["type"]), 2: cbor(case["disposition"]), 3: optional(unhex(case["content"])),
        4: external, 5: params, **unknown.get("body", {})})
    return cbor_map({
        1: cbor(unhex(case["salt"])), 2: cbor(case["sentAt"]), 3: body,
        4: optional(case.get("inReplyTo")), 5: optional(case.get("replaces")),
        6: optional(case.get("fallback")), **unknown.get("content", {})})


def cohort_envelope():
    cases = []
    for case in INPUTS["cohort-envelope"]:
        content = case["content"]
        content = encode_content(content) if isinstance(content, dict) else unhex(content)
        acks = {a["member"]: encode_ack(a["high"], unhex(a["bitmap"])) for a in case["acks"]}
        grants = {g["member"]: encode_supply(g["grants"]) for g in case["grants"]}
        cases.append(case | {"content": content, "encoded": cbor_map({
            1: cbor(case["seq"]), 2: cbor_map(acks) if acks else None,
            3: optional(content), 4: optional(unhex(case["thread"])),
            5: cbor_map(grants) if grants else None,
            6: optional(unhex(case["standingGrant"])),
        })})
    return cases


def introduction():
    """Section 8.6. `firstFrame` names a case of "cohort-envelope", whose encoding it stands for."""
    envelopes = {case["name"]: case["encoded"] for case in cohort_envelope()}
    cases = []
    for case in INPUTS["introduction"]:
        grants = {g["member"]: encode_supply(g["grants"]) for g in case["grants"]}
        if "firstFrame" in case:
            case = case | {"firstFrame": envelopes[case["firstFrame"]]}
        cases.append(case | {"encoded": cbor_map({
            2: cbor_map(grants), 3: cbor(unhex(case["standingGrant"])),
            4: optional(case.get("firstFrame"))})})
    return cases


def content():
    references = {None: None}
    cases = []
    for case in INPUTS["content"]:
        case = case | {name: references[case[name]] for name in ("inReplyTo", "replaces")}
        encoded = encode_content(case)
        reference = u16(CONTENT_HASH) + sequence_hash(
            CONTENT_HASH, "comm-protocol/content-ref/1",
            *map(str.encode, by_member_index(case["cohort"])), case["sender"].encode(),
            unhex(case["salt"]), encoded)
        references[case["name"]] = reference
        case.pop("unknownKeys", None)
        cases.append(case | {"encoded": encoded, "reference": reference})
    return cases


def identity_signatures():
    cases = []
    for case in INPUTS["identity-signatures"]:
        key = private_key(case["suite"], case["seed"])
        message = sequence_hash(case["suite"], case["label"], *map(unhex, case["inputs"]))
        cases.append({
            "suite": case["suite"], "scheme": SUITE_SCHEME[case["suite"]], "seed": case["seed"],
            "publicKey": key.public_key().public_bytes_raw(),
            **pick(case, "label", "inputs"),
            "signature": sign(key, message, "identity-signatures", case,
                              lambda c: unhex(c["signature"])),
        })
    return cases


def sequence_hashes():
    return [case | {"digest": sequence_hash(
        case["suite"], case["label"], *map(unhex, case["inputs"]))}
        for case in INPUTS["sequence-hash"]]


successions = succession()
for area, cases in {
    "identity-descriptor": identity_descriptor(),
    "declaration-key": declaration_key(),
    "succession": successions,
    "key-record": key_record(successions),
    "key-package-record": key_package_record(),
    "leaf-credential": leaf_credential(),
    "member-index": member_index(),
    "ack": ack(),
    "cohort-envelope": cohort_envelope(),
    "introduction": introduction(),
    "content": content(),
    "identity-signatures": identity_signatures(),
    "sequence-hash": sequence_hashes(),
}.items():
    text = json.dumps(cases, indent="\t", default=bytes.hex) + "\n"
    (OUT / f"{area}.json").write_text(text, encoding="utf-8")
