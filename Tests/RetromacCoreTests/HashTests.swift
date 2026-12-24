// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RetromacCore
#if canImport(CryptoKit)
import CryptoKit
#endif

@Test func knownAnswers() {
    let abc = Data("abc".utf8)
    #expect(Hash.sha256Hex(abc) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    #expect(Hash.sha256Hex(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    #expect(Hash.sha1Hex(abc) == "a9993e364706816aba3e25717850c26c9cd0d89d")
    #expect(Hash.sha1Hex(Data()) == "da39a3ee5e6b4b0d3255bfef95601890afd80709")
    #expect(Hash.md5Hex(abc) == "900150983cd24fb0d6963f7d28e17f72")
    #expect(Hash.md5Hex(Data()) == "d41d8cd98f00b204e9800998ecf8427e")
}

@Test func plainSwiftHashesMatchTheKnownAnswers() {
    // The implementation Linux and Windows use, checked on every platform.
    let abc = Data("abc".utf8)
    #expect(Hash.hex(PureHasher<PureSHA256>.hash(abc)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    #expect(Hash.hex(PureHasher<PureSHA1>.hash(abc)) == "a9993e364706816aba3e25717850c26c9cd0d89d")
    #expect(Hash.hex(PureHasher<PureMD5>.hash(abc)) == "900150983cd24fb0d6963f7d28e17f72")
    // 56 bytes: the padding spills into a second block.
    let twoBlocks = Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)
    #expect(Hash.hex(PureHasher<PureSHA256>.hash(twoBlocks)) == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    #expect(Hash.hex(PureHasher<PureSHA1>.hash(twoBlocks)) == "84983e441c3bd26ebaae4aa1f95129e5e54670f1")
    #expect(Hash.hex(PureHasher<PureMD5>.hash(twoBlocks)) == "8215ef0796a20bcaaae116d3876c664a")
}

@Test func plainSwiftHashIsTheSameInPieces() {
    var bytes = [UInt8](repeating: 0, count: 100_003)
    var seed: UInt32 = 12345
    for i in bytes.indices { seed = seed &* 1_664_525 &+ 1_013_904_223; bytes[i] = UInt8(truncatingIfNeeded: seed >> 24) }
    let whole = Hash.hex(PureHasher<PureSHA256>.hash(Data(bytes)))
    for piece in [1, 63, 64, 65, 1000, 4096] {
        var hasher = PureHasher<PureSHA256>()
        for start in stride(from: 0, to: bytes.count, by: piece) {
            hasher.update(Data(bytes[start..<min(start + piece, bytes.count)]))
        }
        #expect(Hash.hex(hasher.finalize()) == whole, "pieces of \(piece)")
    }
}

#if canImport(CryptoKit)
@Test func plainSwiftHashesMatchCryptoKit() {
    var seed: UInt64 = 0x9E3779B97F4A7C15
    for length in [0, 1, 55, 56, 57, 63, 64, 65, 119, 120, 127, 128, 129, 1000, 65_537] {
        let data = Data((0..<length).map { _ -> UInt8 in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return UInt8(truncatingIfNeeded: seed >> 56)
        })
        #expect(Hash.hex(PureHasher<PureSHA256>.hash(data)) == Hash.hex(SHA256.hash(data: data)), "sha256, \(length) bytes")
        #expect(Hash.hex(PureHasher<PureSHA1>.hash(data)) == Hash.hex(Insecure.SHA1.hash(data: data)), "sha1, \(length) bytes")
        #expect(Hash.hex(PureHasher<PureMD5>.hash(data)) == Hash.hex(Insecure.MD5.hash(data: data)), "md5, \(length) bytes")
    }
}
#endif
