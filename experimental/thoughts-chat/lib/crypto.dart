// Pure-Dart cryptography for Thoughts: SHA-256, HMAC, PBKDF2 and
// AES-256-GCM. No third-party dependencies, so the encrypted-backup
// format is fully auditable here and unit-tested against published
// vectors (FIPS 180-4, RFC 7914 PBKDF2, FIPS-197 AES).
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;

const _kSha = <int>[
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;

Uint8List sha256(List<int> input) {
  final h = <int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];
  final bitLen = input.length * 8;
  final msg = BytesBuilder()
    ..add(input)
    ..addByte(0x80);
  while (msg.length % 64 != 56) {
    msg.addByte(0);
  }
  final lenBytes = ByteData(8)..setUint64(0, bitLen);
  msg.add(lenBytes.buffer.asUint8List());
  final data = msg.toBytes();
  final w = List<int>.filled(64, 0);
  for (var chunk = 0; chunk < data.length; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      final o = chunk + i * 4;
      w[i] = (data[o] << 24) | (data[o + 1] << 16) |
          (data[o + 2] << 8) | data[o + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (hh + s1 + ch + _kSha[i] + w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;
      hh = g; g = f; f = e; e = (d + t1) & 0xffffffff;
      d = c; c = b; b = a; a = (t1 + t2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }
  final out = ByteData(32);
  for (var i = 0; i < 8; i++) {
    out.setUint32(i * 4, h[i]);
  }
  return out.buffer.asUint8List();
}

Uint8List hmacSha256(List<int> key, List<int> message) {
  var k = key.length > 64 ? sha256(key) : Uint8List.fromList(key);
  final block = Uint8List(64)..setRange(0, k.length, k);
  final ipad = Uint8List(64);
  final opad = Uint8List(64);
  for (var i = 0; i < 64; i++) {
    ipad[i] = block[i] ^ 0x36;
    opad[i] = block[i] ^ 0x5c;
  }
  final inner = sha256(<int>[...ipad, ...message]);
  return sha256(<int>[...opad, ...inner]);
}

Uint8List pbkdf2Sha256(
    String password, List<int> salt, int iterations, int keyLength) {
  final pw = utf8.encode(password);
  final out = BytesBuilder();
  var blockIndex = 1;
  while (out.length < keyLength) {
    final idx = ByteData(4)..setUint32(0, blockIndex);
    var u = hmacSha256(pw, <int>[...salt, ...idx.buffer.asUint8List()]);
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmacSha256(pw, u);
      for (var j = 0; j < 32; j++) {
        t[j] ^= u[j];
      }
    }
    out.add(t);
    blockIndex++;
  }
  return Uint8List.fromList(out.toBytes().sublist(0, keyLength));
}

bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
}

// ---------------------------------------------------------------- AES-256

final Uint8List _sbox = _buildSbox();

Uint8List _buildSbox() {
  final s = Uint8List(256);
  var p = 1, q = 1;
  while (true) {
    p = (p ^ ((p << 1) & 0xff) ^ ((p & 0x80) != 0 ? 0x1b : 0)) & 0xff;
    q ^= (q << 1) & 0xff;
    q ^= (q << 2) & 0xff;
    q ^= (q << 4) & 0xff;
    q &= 0xff;
    if ((q & 0x80) != 0) q ^= 0x09;
    q &= 0xff;
    var x = q;
    var v = x;
    for (var i = 0; i < 4; i++) {
      x = ((x << 1) | (x >> 7)) & 0xff;
      v ^= x;
    }
    s[p] = (v ^ 0x63) & 0xff;
    if (p == 1) break;
  }
  s[0] = 0x63;
  return s;
}

int _xtime(int x) =>
    (((x << 1) & 0xff) ^ ((x & 0x80) != 0 ? 0x1b : 0)) & 0xff;

int _gmul(int a, int b) {
  var r = 0;
  var x = a;
  var y = b;
  while (y != 0) {
    if ((y & 1) != 0) r ^= x;
    x = _xtime(x);
    y >>= 1;
  }
  return r & 0xff;
}

class Aes256 {
  Aes256(List<int> key) : _roundKeys = _expand(key);
  final List<Uint8List> _roundKeys; // 15 x 16 bytes

  static List<Uint8List> _expand(List<int> key) {
    assert(key.length == 32);
    final w = Uint8List(240);
    w.setRange(0, 32, key);
    var rcon = 1;
    for (var i = 8; i < 60; i++) {
      var t0 = w[(i - 1) * 4], t1 = w[(i - 1) * 4 + 1];
      var t2 = w[(i - 1) * 4 + 2], t3 = w[(i - 1) * 4 + 3];
      if (i % 8 == 0) {
        final tmp = t0;
        t0 = _sbox[t1] ^ rcon;
        t1 = _sbox[t2];
        t2 = _sbox[t3];
        t3 = _sbox[tmp];
        rcon = _xtime(rcon);
      } else if (i % 8 == 4) {
        t0 = _sbox[t0];
        t1 = _sbox[t1];
        t2 = _sbox[t2];
        t3 = _sbox[t3];
      }
      w[i * 4] = w[(i - 8) * 4] ^ t0;
      w[i * 4 + 1] = w[(i - 8) * 4 + 1] ^ t1;
      w[i * 4 + 2] = w[(i - 8) * 4 + 2] ^ t2;
      w[i * 4 + 3] = w[(i - 8) * 4 + 3] ^ t3;
    }
    return List<Uint8List>.generate(
        15, (r) => Uint8List.fromList(w.sublist(r * 16, r * 16 + 16)));
  }

  Uint8List encryptBlock(List<int> input) {
    final s = Uint8List.fromList(input);
    void addRound(int r) {
      for (var i = 0; i < 16; i++) {
        s[i] ^= _roundKeys[r][i];
      }
    }

    addRound(0);
    for (var round = 1; round <= 14; round++) {
      for (var i = 0; i < 16; i++) {
        s[i] = _sbox[s[i]];
      }
      // ShiftRows: state is column-major, s[row + 4*col].
      final t = Uint8List.fromList(s);
      for (var row = 0; row < 4; row++) {
        for (var col = 0; col < 4; col++) {
          s[row + 4 * col] = t[row + 4 * ((col + row) % 4)];
        }
      }
      if (round < 14) {
        for (var col = 0; col < 4; col++) {
          final a0 = s[4 * col], a1 = s[4 * col + 1];
          final a2 = s[4 * col + 2], a3 = s[4 * col + 3];
          s[4 * col] = _gmul(a0, 2) ^ _gmul(a1, 3) ^ a2 ^ a3;
          s[4 * col + 1] = a0 ^ _gmul(a1, 2) ^ _gmul(a2, 3) ^ a3;
          s[4 * col + 2] = a0 ^ a1 ^ _gmul(a2, 2) ^ _gmul(a3, 3);
          s[4 * col + 3] = _gmul(a0, 3) ^ a1 ^ a2 ^ _gmul(a3, 2);
        }
      }
      addRound(round);
    }
    return s;
  }
}

// ------------------------------------------------------------------- GCM

Uint8List _ghash(List<int> h, List<int> data) {
  // data length must be a multiple of 16.
  var y = Uint8List(16);
  for (var off = 0; off < data.length; off += 16) {
    for (var i = 0; i < 16; i++) {
      y[i] ^= data[off + i];
    }
    y = _gf128Mul(y, h);
  }
  return y;
}

Uint8List _gf128Mul(List<int> x, List<int> y) {
  final z = Uint8List(16);
  final v = Uint8List.fromList(y);
  for (var i = 0; i < 128; i++) {
    if (((x[i ~/ 8] >> (7 - (i % 8))) & 1) != 0) {
      for (var j = 0; j < 16; j++) {
        z[j] ^= v[j];
      }
    }
    final lsb = v[15] & 1;
    for (var j = 15; j > 0; j--) {
      v[j] = ((v[j] >> 1) | ((v[j - 1] & 1) << 7)) & 0xff;
    }
    v[0] = (v[0] >> 1) & 0xff;
    if (lsb != 0) v[0] ^= 0xe1;
  }
  return z;
}

Uint8List _pad16(List<int> data) {
  if (data.length % 16 == 0) return Uint8List.fromList(data);
  final out = Uint8List(((data.length ~/ 16) + 1) * 16);
  out.setRange(0, data.length, data);
  return out;
}

class GcmResult {
  GcmResult(this.ciphertext, this.tag);
  final Uint8List ciphertext;
  final Uint8List tag;
}

/// AES-256-GCM, 12-byte nonce, no AAD (backup wrapper fields are not
/// secret; integrity of the payload itself is what the tag proves).
GcmResult aesGcmEncrypt(List<int> key, List<int> nonce, List<int> plaintext) {
  final aes = Aes256(key);
  final h = aes.encryptBlock(Uint8List(16));
  final j0 = Uint8List(16)
    ..setRange(0, 12, nonce)
    ..[15] = 1;
  final ct = _gcmCrypt(aes, j0, plaintext);
  final tag = _gcmTag(aes, h, j0, ct);
  return GcmResult(ct, tag);
}

/// Returns plaintext, or null when the tag does not verify.
Uint8List? aesGcmDecrypt(
    List<int> key, List<int> nonce, List<int> ciphertext, List<int> tag) {
  final aes = Aes256(key);
  final h = aes.encryptBlock(Uint8List(16));
  final j0 = Uint8List(16)
    ..setRange(0, 12, nonce)
    ..[15] = 1;
  final expected = _gcmTag(aes, h, j0, ciphertext);
  if (!constantTimeEquals(expected, tag)) return null;
  return _gcmCrypt(aes, j0, ciphertext);
}

Uint8List _gcmCrypt(Aes256 aes, Uint8List j0, List<int> data) {
  final out = Uint8List(data.length);
  final counter = Uint8List.fromList(j0);
  for (var off = 0; off < data.length; off += 16) {
    // inc32
    var c = (counter[12] << 24) |
        (counter[13] << 16) |
        (counter[14] << 8) |
        counter[15];
    c = (c + 1) & 0xffffffff;
    counter[12] = (c >> 24) & 0xff;
    counter[13] = (c >> 16) & 0xff;
    counter[14] = (c >> 8) & 0xff;
    counter[15] = c & 0xff;
    final ks = aes.encryptBlock(counter);
    final n = data.length - off < 16 ? data.length - off : 16;
    for (var i = 0; i < n; i++) {
      out[off + i] = data[off + i] ^ ks[i];
    }
  }
  return out;
}

Uint8List _gcmTag(Aes256 aes, Uint8List h, Uint8List j0, List<int> ct) {
  final lenBlock = ByteData(16)
    ..setUint64(0, 0) // AAD bit length
    ..setUint64(8, ct.length * 8);
  final s = _ghash(h, <int>[..._pad16(ct), ...lenBlock.buffer.asUint8List()]);
  final ej0 = aes.encryptBlock(j0);
  final tag = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    tag[i] = s[i] ^ ej0[i];
  }
  return tag;
}

// ------------------------------------------------------- encrypted backup

const int kBackupIterations = 120000;
const int kPinIterations = 60000;

/// Wraps a plain backup JSON string in the encrypted format.
String encryptBackup(String plainJson, String passphrase) {
  final salt = randomBytes(16);
  final nonce = randomBytes(12);
  final key = pbkdf2Sha256(passphrase, salt, kBackupIterations, 32);
  final result = aesGcmEncrypt(key, nonce, utf8.encode(plainJson));
  return const JsonEncoder.withIndent('  ').convert(<String, Object?>{
    'app': 'thoughts-encrypted',
    'version': 1,
    'kdf': 'PBKDF2-HMAC-SHA256',
    'iterations': kBackupIterations,
    'cipher': 'AES-256-GCM',
    'salt': base64Encode(salt),
    'nonce': base64Encode(nonce),
    'ciphertext': base64Encode(result.ciphertext),
    'tag': base64Encode(result.tag),
  });
}

bool isEncryptedBackup(String text) {
  try {
    final decoded = jsonDecode(text);
    return decoded is Map && decoded['app'] == 'thoughts-encrypted';
  } catch (_) {
    return false;
  }
}

/// Returns the inner plain backup JSON, or null for a wrong
/// passphrase / tampered / malformed file.
String? decryptBackup(String text, String passphrase) {
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map || decoded['app'] != 'thoughts-encrypted') {
      return null;
    }
    final iterations = (decoded['iterations'] as num?)?.toInt() ?? 0;
    if (iterations < 10000 || iterations > 2000000) return null;
    final salt = base64Decode(decoded['salt'] as String);
    final nonce = base64Decode(decoded['nonce'] as String);
    final ct = base64Decode(decoded['ciphertext'] as String);
    final tag = base64Decode(decoded['tag'] as String);
    if (nonce.length != 12 || tag.length != 16) return null;
    final key = pbkdf2Sha256(passphrase, salt, iterations, 32);
    final plain = aesGcmDecrypt(key, nonce, ct, tag);
    if (plain == null) return null;
    return utf8.decode(plain);
  } catch (_) {
    return null;
  }
}

// --------------------------------------------------------------------- PIN

class PinRecord {
  PinRecord(this.saltB64, this.hashB64);
  final String saltB64;
  final String hashB64;
}

PinRecord hashPin(String pin) {
  final salt = randomBytes(16);
  final hash = pbkdf2Sha256(pin, salt, kPinIterations, 32);
  return PinRecord(base64Encode(salt), base64Encode(hash));
}

bool verifyPin(String pin, String saltB64, String hashB64) {
  try {
    final salt = base64Decode(saltB64);
    final expected = base64Decode(hashB64);
    final actual = pbkdf2Sha256(pin, salt, kPinIterations, 32);
    return constantTimeEquals(actual, expected);
  } catch (_) {
    return false;
  }
}


// ------------------------------------------------- isolate entry points
// PBKDF2 at these iteration counts must never run on the UI isolate.

String _encryptJob(List<String> args) => encryptBackup(args[0], args[1]);
String? _decryptJob(List<String> args) => decryptBackup(args[0], args[1]);
List<String> _hashPinJob(String pin) {
  final r = hashPin(pin);
  return <String>[r.saltB64, r.hashB64];
}

bool _verifyPinJob(List<String> args) =>
    verifyPin(args[0], args[1], args[2]);

Future<String> encryptBackupAsync(String plainJson, String passphrase) =>
    compute(_encryptJob, <String>[plainJson, passphrase]);

Future<String?> decryptBackupAsync(String text, String passphrase) =>
    compute(_decryptJob, <String>[text, passphrase]);

Future<PinRecord> hashPinAsync(String pin) async {
  final r = await compute(_hashPinJob, pin);
  return PinRecord(r[0], r[1]);
}

Future<bool> verifyPinAsync(String pin, String saltB64, String hashB64) =>
    compute(_verifyPinJob, <String>[pin, saltB64, hashB64]);
