#!/usr/bin/env python3
"""Independent canonical Base64 + SHA-1 WebSocket protocol oracle.

Run: python3 test-websocket-handshake-oracle.py PROGRAM [ARGS...]
No runtime dependencies beyond Python's standard library. No networking.
"""
import base64
import hashlib
import random
import sys
sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command

GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
ALPHABET = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
EXAMPLE = b"dGhlIHNhbXBsZSBub25jZQ=="


def oracle(key):
    try:
        decoded = base64.b64decode(key, validate=True)
    except (ValueError, base64.binascii.Error):
        return None
    if len(decoded) != 16 or base64.b64encode(decoded) != key:
        return None
    return base64.b64encode(hashlib.sha1(key + GUID).digest())


def cases():
    rng = random.Random(6455)
    yield EXAMPLE
    yield base64.b64encode(bytes(16))
    yield base64.b64encode(bytes([255] * 16))
    for tail in range(256):
        # Exercise every possible last byte and every canonical pad-bit shape.
        yield base64.b64encode(bytes(rng.randrange(256) for _ in range(15)) + bytes([tail]))
    for size in (0, 1, 2, 3, 15, 16, 20, 22, 23, 24, 25, 26, 36, 64, 96):
        yield b"A" * size
        yield base64.b64encode(bytes(size))
    for i in range(22):
        for replacement in b"= _-\t\r\n\x00\x7f\xff":
            yield EXAMPLE[:i] + bytes([replacement]) + EXAMPLE[i + 1:]
    for i in (22, 23):
        for byte in (0, 10, 32, 47, 65, 255):
            yield EXAMPLE[:i] + bytes([byte]) + EXAMPLE[i + 1:]
    for byte in ALPHABET:
        yield EXAMPLE[:21] + bytes([byte]) + b"=="
    yield b" " + EXAMPLE
    yield EXAMPLE + b" "
    yield EXAMPLE.rstrip(b"=")


def main():
    command, in_process = oracle_command(sys.argv[1:])
    unique = list(dict.fromkeys(cases()))
    accepted = rejected = 0
    actual = invoke_cases(command, unique, in_process=in_process)
    for key, result in zip(unique, actual):
        expected = oracle(key)
        if expected is None:
            if (result.returncode, result.stdout, result.stderr) != (2, b"", b"Invalid WebSocket key.\n"):
                raise AssertionError((key, result))
            rejected += 1
        else:
            if (result.returncode, result.stdout, result.stderr) != (0, expected, b""):
                raise AssertionError((key, result, expected))
            accepted += 1
    if accepted + rejected != len(unique):
        raise AssertionError("Incomplete WebSocket key oracle.")
    print(f"PASS: {accepted} exact SHA-1/Base64 responses and {rejected} malformed canonical-key refusals.")


if __name__ == "__main__":
    main()
