import Foundation

@main enum NativeTests {
    static func main() throws {
        try testUIKitImages()
        try ProtocolVectors.run()
        try BinaryFraming.run()
        try ProviderMetadataTest.run()
    }

    static func testUIKitImages() throws {
        let png = Data([137,80,78,71,13,10,26,10,0])
        func archive(_ payloads: [Data]) throws -> Data {
            let objects: [Any] = ["$null", ["UIImageData": 2]] + payloads
            return try PropertyListSerialization.data(fromPropertyList: ["$archiver":"NSKeyedArchiver", "$objects":objects], format:.binary, options:0)
        }
        let wrapped = try archive([png])
        let jpeg = Data([255,216,255,224])
        let photo = try archive([jpeg])
        precondition(uiKitImageData(photo) == jpeg)
        let ambiguous = try archive([png, png])
        let invalid = try archive([Data([1,2,3])])
        precondition(uiKitImageData(wrapped) == png)
        precondition(uiKitImageData(ambiguous) == nil && uiKitImageData(invalid) == nil)
    }
}
