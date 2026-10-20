"""Publish the KMS signing key as a JWKS document.

Entra fetches the JWKS to verify an assertion's signature, and a JWK carries the RSA
modulus and exponent base64url-encoded. Terraform cannot parse a DER public key, so this
runs once at apply time and writes the result to the issuer bucket.

Idempotent: re-running republishes the same document, which is also how a key rotation
reaches the issuer.
"""

import base64
import json
import os

import boto3

KMS_KEY_ID = os.environ["KMS_KEY_ID"]
BUCKET = os.environ["BUCKET"]


def _b64u(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _der_rsa_public_numbers(der: bytes):
    """Return (modulus, exponent) from a DER SubjectPublicKeyInfo, without a crypto library.

    Lambda's Python runtime ships boto3 but not `cryptography`, and pulling a compiled
    dependency in for one parse is not worth a layer. This is a minimal DER walk: the
    SubjectPublicKeyInfo wraps a BIT STRING whose contents are the RSAPublicKey SEQUENCE
    of two INTEGERs.
    """

    def read_len(buf, i):
        n = buf[i]
        i += 1
        if n < 0x80:
            return n, i
        count = n & 0x7F
        return int.from_bytes(buf[i:i + count], "big"), i + count

    i = 0
    assert der[i] == 0x30, "expected SubjectPublicKeyInfo SEQUENCE"
    i += 1
    _, i = read_len(der, i)

    # AlgorithmIdentifier — skipped whole.
    assert der[i] == 0x30
    i += 1
    alg_len, i = read_len(der, i)
    i += alg_len

    # BIT STRING wrapping RSAPublicKey, with a leading unused-bits byte.
    assert der[i] == 0x03, "expected BIT STRING"
    i += 1
    _, i = read_len(der, i)
    assert der[i] == 0x00, "expected zero unused bits"
    i += 1

    assert der[i] == 0x30, "expected RSAPublicKey SEQUENCE"
    i += 1
    _, i = read_len(der, i)

    def read_int(buf, i):
        assert buf[i] == 0x02, "expected INTEGER"
        i += 1
        ln, i = read_len(buf, i)
        val = buf[i:i + ln]
        # DER signs integers, so a high bit forces a leading zero the JWK must not carry.
        return val.lstrip(b"\x00"), i + ln

    modulus, i = read_int(der, i)
    exponent, i = read_int(der, i)
    return modulus, exponent


def handler(event, context):
    kms = boto3.client("kms")
    resp = kms.get_public_key(KeyId=KMS_KEY_ID)
    modulus, exponent = _der_rsa_public_numbers(resp["PublicKey"])

    # kid must match the assertion header, and the workload derives it the same way:
    # the key id is the one stable identifier both sides already have.
    kid = KMS_KEY_ID

    jwks = {
        "keys": [
            {
                "kty": "RSA",
                "use": "sig",
                "alg": "RS256",
                "kid": kid,
                "n": _b64u(modulus),
                "e": _b64u(exponent),
            }
        ]
    }

    boto3.client("s3").put_object(
        Bucket=BUCKET,
        Key="keys",
        Body=json.dumps(jwks).encode("utf-8"),
        ContentType="application/json",
    )
    return {"published": True, "kid": kid}
