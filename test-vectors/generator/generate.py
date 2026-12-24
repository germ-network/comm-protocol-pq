"""Writes the test vectors of Comm Protocol (PQ), one JSON file per area, from inputs.json.

Section numbers are those of comm-protocol-pq.md. This script is written from that text and
those it cites, not from the Swift code, so that a misreading in one shows as a difference. It
doesn't write the ed25519-*.json files.

Needs requirements.txt, and https://github.com/trailofbits/sequencehash-py at the commit that
.github/workflows/ci.yml names on PYTHONPATH.
"""

import hashlib
import hmac
import json
from functools import cache
from itertools import count
from math import ceil
from pathlib import Path

import cbor2
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.asymmetric.mldsa import MLDSA65PrivateKey
from cryptography.hazmat.primitives.asymmetric.mlkem import MLKEM768PrivateKey
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from sequencehash import SequenceHash

HERE = Path(__file__).resolve().parent
OUT = HERE.parent
INPUTS = json.loads((HERE / "inputs.json").read_text(encoding="utf-8"))

SUITE_HASH = {0: "sha256", 1: "sha256"}  # Section 4
SUITE_SCHEME = {0: 0x0807, 1: 0x0905}
CLAIM_ATPROTO = 1
CONTEXT_TAG = {"2p_mls": 1, "bundle": 2, "prejoin": 3}  # Section 13.5
MLDSA_CONTEXT = b"comm-protocol/1"
MLS_MLDSA_CONTEXT = b""  # RFC 9420 Section 5.1.2 names none: read as the empty one
MLDSA65_SIGNATURE_SIZE = 3309
SUITE_0_PREFIX = b"comm-protocol/suite0-sign/1"
NSID = "lexicon.placeholder.messaging."
ACK_WINDOW = 1024  # Section 9.3
CONTENT_HASH = 1  # Section 9.4: fixed by the content format, not by the sender's suite

MLS10 = 1  # RFC 9420 Section 6
CIPHERSUITE = 0x0021  # Section 8.3
LEAF_KEY_SCHEME = 0x0905  # ML-DSA-65, by the ciphersuite
CREDENTIAL_TYPE = 0xF000  # Section 8.4: plus the suite
MLS_SLIM_KEY_PACKAGE = 0x0008  # draft-robert-mls-slim-01 Section 16.2
SLIM_MLS = 0x000C  # draft-robert-mls-slim-01 Section 16.1
APP_DATA_DICTIONARY = 0x0006  # draft-ietf-mls-extensions-09 Section 7.2.1
# draft-robert-mls-slim-01 Section 7.2 leaves it TBD; this one is from the private-use range.
OUTER_KEY_PACKAGE_HASH = 0x8001

# Section 9.5: SEAL-attachment, a row of [SEAL] Section 7, with AES-256-GCM and HKDF-SHA-256
SEAL_PROTOCOL = b"SEAL-RO-v1"
SEAL_AEAD = 0x0002
SEAL_KDF = 0x0001
SEAL_SNAPSHOT = 0x0003  # the epoch digest tree
SEAL_CIPHERTEXT_DIGEST = 1
SEAL_DERIVED_NONCE = 1
SEGMENT_MAX = 65536
EPOCH_LENGTH = 10  # the logarithm of an epoch's segment count
SEAL_HASH_SIZE = 32
SEAL_TAG_SIZE = 16
SEAL_NONCE_SIZE = 12


def u16(value):
    return value.to_bytes(2, "big")


def u32(value):
    return value.to_bytes(4, "big")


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


def sign(key, message, area, fields, read, context=MLDSA_CONTEXT):
    """Signs M (Section 4.1), or what MLS signs, with its context.

    An ML-DSA signature is random, so the one `read` finds in the existing output case with
    these fields is kept while it verifies.
    """
    if isinstance(key, Ed25519PrivateKey):
        return key.sign(SUITE_0_PREFIX + message)
    try:
        cases = json.loads((OUT / f"{area}.json").read_text(encoding="utf-8"))
        existing = read(next(case for case in cases if pick(case, *fields) == fields))
        key.public_key().verify(existing, message, context)
        return existing
    except Exception:  # absent, or damaged in whatever way
        return key.sign(message, context)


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


def encode_leaf_credential(identity, tag, value, scheme, leaf_key, *existing):
    """M and the encoded LeafCredential (Section 8.4)."""
    message = sequence_hash(
        identity["suite"], "comm-protocol/leaf-credential/1", identity["reference"], u16(tag),
        value, u16(scheme), leaf_key)
    return message, cbor_map({
        1: cbor(identity["reference"]), 2: cbor([tag, value]), 3: cbor(scheme),
        4: cbor(sign(identity["key"], message, *existing))})


def vector(*items):
    """A variable-size vector (RFC 9420 Section 2.1.2)."""
    data = b"".join(items)
    assert len(data) < 1 << 14
    return (bytes([len(data)]) if len(data) < 64 else u16(1 << 14 | len(data))) + data


def labeled(label, content):
    """RefHashInput and SignContent, which have one form (RFC 9420 Sections 5.2 and 5.1.2)."""
    return vector(b"MLS 1.0 " + label.encode()) + vector(content)


def mls_hash(data):
    return hashlib.sha384(data).digest()


def slim_reference(kind, value):
    """draft-robert-mls-slim-01 Section 4."""
    return mls_hash(labeled(f"SlimMLS {kind}", value))


def slim_key_package(case, identity):
    """The SlimKeyPackage of a batch of one, and the objects it references.

    draft-robert-mls-slim-01 Section 7.3.
    """
    def existing(index):  # each object that holds a signature ends with it
        return ("key-package-record", pick(case, "name"),
                lambda c: unhex(c["objects"][index])[-MLDSA65_SIGNATURE_SIZE:])

    init_key, encryption_key = (
        MLKEM768PrivateKey.from_seed_bytes(unhex(case[seed])).public_key().public_bytes_raw()
        for seed in ("initSeed", "encryptionSeed"))
    signer = MLDSA65PrivateKey.from_seed_bytes(unhex(case["signatureSeed"]))
    signature_key = signer.public_key().public_bytes_raw()
    assert identity["suite"] != 0  # Section 8.4: suite 0 has no credential type
    credential_type, grease = u16(CREDENTIAL_TYPE + identity["suite"]), u16(case["grease"])
    _, credential = encode_leaf_credential(
        identity, CONTEXT_TAG["prejoin"], b"", LEAF_KEY_SCHEME, signature_key, *existing(3))
    objects = [vector(init_key), vector(encryption_key), vector(signature_key),
               credential_type + vector(credential)]
    init_key_ref, *leaf_refs = (
        vector(slim_reference(kind, value)) for kind, value in zip(
            ("HPKEPublicKey", "HPKEPublicKey", "SignaturePublicKey", "Credential"), objects))

    version = u16(MLS10) + u16(CIPHERSUITE)
    grease_extension = grease + vector()
    outer = version + init_key_ref + vector(grease_extension)
    dictionary = vector(  # draft-ietf-mls-extensions-09 Section 4.6
        u16(OUTER_KEY_PACKAGE_HASH) + vector(vector(mls_hash(outer))))
    leaf = b"".join([
        *leaf_refs,
        vector(u16(MLS10)), vector(u16(CIPHERSUITE), grease),  # RFC 9420 Section 7.2
        vector(u16(APP_DATA_DICTIONARY), u16(SLIM_MLS), grease), vector(grease),
        vector(credential_type, grease),
        b"\1", u64(0), u64(2**64 - 1),  # key_package, and the lifetime of Section 6.1.3
        vector(u16(APP_DATA_DICTIONARY) + vector(dictionary), grease_extension)])
    leaf_index, tree_size = 0, 1
    # draft-robert-mls-slim-01 Section 7.1 leaves HashWithLabel undefined: read as the hash of
    # what SignWithLabel signs.
    root = mls_hash(labeled("SlimKeyPackageLeaf", leaf))
    batch = version + leaf_refs[1] + u32(tree_size) + vector(root)
    signature = vector(sign(signer, labeled("SlimKeyPackageBatchTBS", batch), *existing(4),
                            context=MLS_MLDSA_CONTEXT))
    # Section 4 of the draft hashes TLS encodings, Section 7.3 "the raw signature bytes": read as
    # the signature with its length.
    signature_ref = vector(slim_reference("Signature", signature))
    proof = u32(leaf_index) + u32(tree_size) + vector()
    return outer + leaf + signature_ref + proof, [*objects, signature]


def key_package_record():
    cases = []
    for case in INPUTS["key-package-record"]:
        identity = descriptor(case["descriptor"])
        key_package, objects = slim_key_package(case, identity)
        reference = slim_reference("KeyPackage Reference", key_package)
        signatures, versions_input, message = sign_record(
            "key-package-record", case, "keyPackage", reference,
            case["relay"].encode(), u64(case["counter"]), case["repository"].encode())
        cases.append({
            **pick(case, "name", "repository"),
            "identityDescriptor": identity["encoded"],
            "keyPackage": u16(MLS10) + u16(MLS_SLIM_KEY_PACKAGE) + key_package,
            "objects": objects, "slimKeyPackageRef": reference,
            **pick(case, "relay", "counter"),
            "signatures": signatures, "versionsInput": versions_input, "message": message,
        })
    return cases


def leaf_credential():
    cases = []
    for case in INPUTS["leaf-credential"]:
        identity = descriptor(case["descriptor"])
        tag = CONTEXT_TAG[case["context"]]
        message, encoded = encode_leaf_credential(
            identity, tag, unhex(case["contextValue"]), case["leafKeyScheme"],
            unhex(case["leafKey"]), "leaf-credential", pick(case, "name"),
            lambda c: cbor2.loads(unhex(c["encoded"]))[4])
        cases.append({
            "name": case["name"], "seed": identity["seed"], "descriptor": identity["encoded"],
            "contextTag": tag,
            **pick(case, "contextValue", "leafKeyScheme", "leafKey"),
            "message": message, "encoded": encoded,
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
            2: cbor_map(grants) if grants else None, 3: cbor(unhex(case["standingGrant"])),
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


def seal_digest(data):
    """LH ([RAAE] Section 4.3)."""
    return hmac.digest(b"raAE-LP-v1", data, "sha256")


def seal_encode(*fields):
    """[RAAE] Section 4.3, which has a digest stand for a longer field."""
    assert all(len(field) <= 0xFFFE for field in fields)
    return b"".join(u16(len(field)) + field for field in fields)


def seal_kdf(label, key, info, size=SEAL_HASH_SIZE):
    """[RAAE] Section 4.3.1, with one block of HKDF-Expand."""
    assert size <= 32
    prk = hmac.digest(SEAL_PROTOCOL, seal_encode(SEAL_PROTOCOL, label, key), "sha256")
    info = seal_encode(SEAL_PROTOCOL, label, *info, u16(size))
    return hmac.digest(prk, info + b"\1", "sha256")[:size]


def payload_info(salt):
    """[RAAE] Section 4.4.1."""
    return [u16(SEAL_AEAD), u32(SEGMENT_MAX), u16(SEAL_KDF), u16(SEAL_SNAPSHOT),
            bytes([SEAL_CIPHERTEXT_DIGEST]), bytes([SEAL_DERIVED_NONCE]), bytes([EPOCH_LENGTH]),
            salt]


def encrypt_segments(key, parameters, segments):
    """The AEAD output of each segment, and its leaf ([RAAE] Sections 4.5, 4.7.2 and 4.8.1).

    A leaf ends in the segment's associated data, which is empty with a derived nonce and no A_i.
    """
    payload_key = seal_kdf(b"payload_key", key, parameters)
    nonce_base = int.from_bytes(seal_kdf(b"nonce_base", key, parameters, SEAL_NONCE_SIZE), "big")
    sealed = []
    for index, segment in enumerate(segments):
        epoch_key = seal_kdf(b"epoch_key", payload_key, [u64(index >> EPOCH_LENGTH)])
        counter = index << 1 | (index == len(segments) - 1)
        nonce = (nonce_base ^ counter).to_bytes(SEAL_NONCE_SIZE, "big")
        output = AESGCM(epoch_key).encrypt(nonce, segment, None)
        ciphertext, tag = output[:-SEAL_TAG_SIZE], output[-SEAL_TAG_SIZE:]
        sealed.append((ciphertext, seal_digest(ciphertext) + tag + u64(counter)))
    return sealed


def epoch_digest_tree(snap_key, context, leaves):
    """The epoch heads and the keyed snapshot ([SEAL] Section 5.3)."""
    size = 1 << EPOCH_LENGTH
    epochs = [leaves[start:start + size] for start in range(0, len(leaves), size)]
    heads = [seal_kdf(b"snap_epoch", snap_key, [
        *context, u64(len(epoch)), seal_digest(seal_encode(*epoch))]) for epoch in epochs]
    return heads, seal_kdf(b"snap_epoch_root", snap_key, [
        *context, u64(len(leaves)), seal_digest(b"".join(heads))])


def seal_header_length(segments):
    """[SEAL] Section 4.5: the salt, commitment and snapshot, the epoch heads, the entries."""
    epochs = ceil(segments / (1 << EPOCH_LENGTH))
    return (32 + (2 + epochs) * SEAL_HASH_SIZE
            + segments * (SEAL_HASH_SIZE + SEAL_TAG_SIZE))


def leading_slot(segments):
    return -seal_header_length(segments) % SEGMENT_MAX


def longest_from_slot(segments):
    return leading_slot(segments) + (segments - 1) * SEGMENT_MAX


def segments_from_slot(length):
    """The fewest segments that fill the slot with none empty; None where no count does."""
    if length <= leading_slot(1):
        return 1
    fewest = ceil(length / SEGMENT_MAX)  # fewer can't hold it; two more would leave one empty
    return next((segments for segments in (fewest, fewest + 1) if leading_slot(segments)
                 and 0 <= longest_from_slot(segments) - length < SEGMENT_MAX), None)


def attachment_geometry(length):
    """The length of the padding, and of each segment (Section 9.5)."""
    segments = segments_from_slot(length)
    if segments is None:
        segments = ceil(length / SEGMENT_MAX)
        padding, first = leading_slot(segments), SEGMENT_MAX
    else:
        padding, first = 0, min(length, leading_slot(segments))
    if segments == 1:
        return padding, [first]
    last = length - first - (segments - 2) * SEGMENT_MAX
    return padding, [first, *[SEGMENT_MAX] * (segments - 2), last]


@cache
def attachment_edges():
    first = next(length for length in (longest_from_slot(segments) + 1 for segments in count(1))
                 if segments_from_slot(length) is None)
    last = next(length for length in count(first) if segments_from_slot(length + 1) is not None)
    return {"longest of 1 segment": longest_from_slot(1),
            "longest of 2 segments": longest_from_slot(2),
            "longest of 1 epoch": longest_from_slot(1 << EPOCH_LENGTH),
            "first of the first padded run": first,
            "longest of its first segment count": ceil(first / SEGMENT_MAX) * SEGMENT_MAX,
            "last of the first padded run": last}


def attachment_length(case):
    if "plaintextLength" in case:
        return case["plaintextLength"]
    return attachment_edges()[case["edge"]] + case.get("add", 0)


def attachment():
    cases = []
    for case in INPUTS["attachment"]:
        key, salt = unhex(case["contentKey"]), unhex(case["salt"])
        plaintext = bytes(i % 251 for i in range(attachment_length(case)))
        plaintext_digest = seal_digest(plaintext)
        padding, lengths = attachment_geometry(len(plaintext))
        ends = [sum(lengths[:i + 1]) for i in range(len(lengths))]
        parameters = payload_info(salt)
        commitment = seal_kdf(b"commit", key, [*parameters, plaintext_digest])
        sealed = encrypt_segments(key, parameters, [
            plaintext[end - length:end] for end, length in zip(ends, lengths)])
        heads, snapshot = epoch_digest_tree(
            seal_kdf(b"snap_key", key, parameters), [*parameters, commitment],
            [leaf for _, leaf in sealed])
        seal_header = salt + commitment + snapshot
        entries = [leaf[:SEAL_HASH_SIZE + SEAL_TAG_SIZE] for _, leaf in sealed]
        header = b"".join([seal_header, *heads, *entries])
        assert len(header) == seal_header_length(len(lengths))
        blob = b"".join([header, bytes(padding), *(ciphertext for ciphertext, _ in sealed)])
        cases.append({
            "name": case["name"], "plaintextLength": len(plaintext),
            **pick(case, "contentKey", "salt"),
            "sealHeader": seal_header, "ciphertextDigest": seal_digest(blob),
            "plaintextDigest": plaintext_digest,
            "prefixDigests": [seal_digest(plaintext[:end]) for end in ends], "blob": blob,
        })
    return cases


def attachment_layout():
    cases = []
    for case in INPUTS["attachment-layout"]:
        length = attachment_length(case)
        padding, lengths = attachment_geometry(length)
        header = seal_header_length(len(lengths))
        cases.append({
            "name": case["name"], "plaintextLength": length, "segmentCount": len(lengths),
            "headerLength": header, "paddingLength": padding, "firstSegmentLength": lengths[0],
            "blobLength": header + padding + length,
        })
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
    "attachment": attachment(),
    "attachment-layout": attachment_layout(),
    "identity-signatures": identity_signatures(),
    "sequence-hash": sequence_hashes(),
}.items():
    text = json.dumps(cases, indent="\t", default=bytes.hex) + "\n"
    (OUT / f"{area}.json").write_text(text, encoding="utf-8")
