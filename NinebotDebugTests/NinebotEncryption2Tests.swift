import XCTest
@testable import NinebotDebug

final class NinebotEncryption2Tests: XCTestCase {
    func testInitialMaskRoundTripAndWireFormat() throws {
        let enc = try NinebotEncryption2(bluetoothName: "0WDAB2422J3513")
        let plain = NinebotProtocol.dataFromHex("5AA5003E045B00")
        let wire = try enc.encryptInitial(plain)
        XCTAssertEqual(wire.count, plain.count + 6)
        XCTAssertEqual(wire.prefix(3), Data([0x5A, 0xA5, 0x00]))
        let recovered = try enc.decryptInitial(wire)
        XCTAssertEqual(recovered, plain)
    }

    func testSessionEncryptDecryptFragmentationAndTamperDetection() throws {
        // Exact test vector from Android DisplayCapProtocolSelfTest.java
        let enc = try NinebotEncryption2(bluetoothName: "NINEBOT_TEST")
        try enc.establish(
            password16: NinebotProtocol.dataFromHex("00112233445566778899AABBCCDDEEFF"),
            auth16: NinebotProtocol.dataFromHex("FFEEDDCCBBAA99887766554433221100")
        )

        for enabled in [false, true] {
            let request = DisplayCapProtocol.setRequest(enabled: enabled)
            let encReq = try enc.encryptFrame(counter: 2, plainFrame: request)
            let decReq = try enc.decryptFrame(encReq)
            XCTAssertTrue(decReq.valid)
            XCTAssertEqual(decReq.counter, 2)
            XCTAssertEqual(decReq.plain, request)

            let ack = NinebotProtocol.dataFromHex(enabled ? "5AA503013E71F7020119" : "5AA503013E71F7020019")
            var wire = try enc.encryptFrame(counter: 3, plainFrame: ack)
            XCTAssertEqual(wire.count, 16)

            // Every split point reassembles cleanly
            for split in 0...wire.count {
                let buf = EncryptedNotificationBuffer()
                var frames = buf.append(Data(wire.prefix(split)))
                frames.append(contentsOf: buf.append(Data(wire.dropFirst(split))))
                XCTAssertEqual(frames.count, 1)
                let decoded = try enc.decryptFrame(frames[0])
                XCTAssertTrue(decoded.valid)
                XCTAssertEqual(try DisplayCapProtocol.readEnabled(decoded.plain), enabled)
            }

            // 1-byte notifications reassemble cleanly
            let byteBuf = EncryptedNotificationBuffer()
            var received = 0
            for byte in wire {
                received += byteBuf.append(Data([byte])).count
            }
            XCTAssertEqual(received, 1)

            // Coalesced notifications + leading junk bytes reassemble cleanly
            let coalesced = Data([0xFF, 0x00]) + wire + wire
            XCTAssertEqual(EncryptedNotificationBuffer().append(coalesced).count, 2)

            // Tampering fails 4-byte CBC-MAC
            wire[8] ^= 0x01
            let tampered = try enc.decryptFrame(wire)
            XCTAssertFalse(tampered.valid)
        }
    }

    func testCryptoErrorBoundaries() throws {
        let enc = try NinebotEncryption2(bluetoothName: "TEST")
        XCTAssertThrowsError(try enc.encryptFrame(counter: 2, plainFrame: Data([0x5A, 0xA5, 0x00, 0x3E, 0x01, 0x01, 0x00])))
        XCTAssertThrowsError(try enc.establish(password16: Data(count: 15), auth16: Data(count: 16)))
        try enc.establishPairing(auth16: Data(count: 16))
        XCTAssertThrowsError(try enc.encryptFrame(counter: 0, plainFrame: Data([0x5A, 0xA5, 0x00, 0x3E, 0x01, 0x01, 0x00])))
        XCTAssertThrowsError(try enc.encryptFrame(counter: 70_000, plainFrame: Data([0x5A, 0xA5, 0x00, 0x3E, 0x01, 0x01, 0x00])))
        XCTAssertThrowsError(try enc.encryptInitial(Data([0x00, 0x00, 0x00])))
    }

    func testPairingKeyStorePersistence() throws {
        let store = InMemoryPairingKeyStore()
        let key16 = NinebotEncryption2.randomBytes(16)
        try store.save(vehicleKey: "0wdab2422j3513", key16: key16)
        XCTAssertEqual(store.load(vehicleKey: "0WDAB2422J3513"), key16)
        try store.delete(vehicleKey: "0WDAB2422J3513")
        XCTAssertNil(store.load(vehicleKey: "0WDAB2422J3513"))
        XCTAssertThrowsError(try store.save(vehicleKey: "0WDAB2422J3513", key16: Data(count: 8)))
    }
}
