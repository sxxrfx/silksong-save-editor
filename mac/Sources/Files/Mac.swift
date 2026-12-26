import CommonCrypto
import Core
import Compression
import Darwin

public func aes(_ blocks: [UInt8], _ encrypt: Bool) -> [UInt8] {
    [UInt8](unsafeUninitializedCapacity: blocks.count) { out, count in
        let done = CCCrypt(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                           Container.key, Container.key.count, nil, blocks, blocks.count, out.baseAddress, blocks.count, &count)
        if done != kCCSuccess { count = 0 }
    }
}

public func fingerprint(_ bytes: [UInt8]) -> String {
    var hash = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
    CC_SHA256(bytes, CC_LONG(bytes.count), &hash)
    return hash.prefix(8).map { byte in
        let hex = String(byte, radix: 16)
        return hex.count == 1 ? "0" + hex : hex
    }.joined()
}

func compress(_ bytes: [UInt8]) -> [UInt8]? {
    let packed = [UInt8](unsafeUninitializedCapacity: bytes.count + 4096) { out, count in
        count = compression_encode_buffer(out.baseAddress!, out.count, bytes, bytes.count, nil, COMPRESSION_LZFSE)
    }
    return packed.isEmpty ? nil : packed
}

public func decompress(_ bytes: ArraySlice<UInt8>, size: Int, _ kind: compression_algorithm = COMPRESSION_LZFSE) -> [UInt8]? {
    let whole = [UInt8](unsafeUninitializedCapacity: size + 1) { out, count in
        count = bytes.withUnsafeBufferPointer {
            compression_decode_buffer(out.baseAddress!, size + 1, $0.baseAddress!, $0.count, nil, kind)
        }
    }
    return whole.count == size ? whole : nil
}

public func readBook(_ path: String) -> Book? {
    guard let file = try? readFile(path), file.count > 4 else { return nil }
    let size = file.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
    return decompress(file.dropFirst(4), size: size, COMPRESSION_ZLIB).map { Book(String(decoding: $0, as: UTF8.self)) }
}
