import Foundation

// MARK: - Sony A7R III (ILCE-7RM3) PTP / SDIO Constants

enum SonyPTPOpCode: UInt16 {
    // Standard PTP (ISO 15740)
    case getDeviceInfo              = 0x1001
    case openSession                = 0x1002
    case closeSession               = 0x1003
    case getStorageIDs              = 0x1004
    case getObjectInfo              = 0x1008
    case getObject                  = 0x1009

    // Sony Vendor Extensions (PC Remote / SDIO)
    case sonySDIOConnect            = 0x9201
    case sonySDIOGetExtDeviceInfo   = 0x9202
    case sonySDIOSetExtDeviceProp   = 0x9205
    case sonySDIOControlDevice      = 0x9207
    case sonySDIOGetAllExtPropInfo  = 0x9209
}

enum SonyPTPResponseCode: UInt16 {
    case ok                         = 0x2001
    case generalError               = 0x2002
    case sessionNotOpen             = 0x2003
    case operationNotSupported      = 0x2005
    case parameterNotSupported      = 0x2006
    case incompleteTransfer         = 0x2007
    case invalidObjectHandle        = 0x2009
    case deviceBusy                 = 0x2019
    case sessionAlreadyOpen         = 0x201E
    case unknown                    = 0x0000

    init(raw: UInt16) {
        self = SonyPTPResponseCode(rawValue: raw) ?? .unknown
    }
}

enum SonyPTPHandle {
    /// Virtual object handle for real-time Live View JPEG frames on Sony Alpha cameras (including A7R III)
    static let liveView: UInt32 = 0xFFFFC002
}

enum SonyControlProperty: UInt32 {
    /// Half-press shutter (AF / AE Lock)
    case shutterS1      = 0xD2C1
    /// Full-press shutter (Capture Still)
    case shutterS2      = 0xD2C2
    /// Movie record button toggle
    case movieRecord    = 0xD2C8
}

enum SonyDeviceProperty: UInt16 {
    /// Live View status (0x01 = Live View Ready)
    case liveViewStatus = 0xD221
}

enum SonyButtonState: UInt16 {
    case up   = 0x0001
    case down = 0x0002
}

// MARK: - ImageCaptureCore PTP Packet Builder & Parser

struct PTPCommandPacket {
    let opCode: UInt16
    let parameters: [UInt32]

    /// Builds the compact PTP command buffer expected by Apple's `ICCameraDevice.requestSendPTPCommand`:
    /// `[opCode: UInt16 LE][param0: UInt32 LE][param1: UInt32 LE]...`
    /// ImageCaptureCore wraps this internally into the USB PTP container (adding length, type, and transaction ID).
    func serializeForImageCapture() -> Data {
        var data = Data(capacity: 2 + parameters.count * 4)
        var leOp = opCode.littleEndian
        withUnsafeBytes(of: &leOp) { data.append(contentsOf: $0) }
        for param in parameters {
            var leParam = param.littleEndian
            withUnsafeBytes(of: &leParam) { data.append(contentsOf: $0) }
        }
        return data
    }

    var hexSummary: String {
        let paramsText = parameters.map { String(format: "0x%08X", $0) }.joined(separator: ", ")
        return String(format: "Op=0x%04X [%@]", opCode, paramsText)
    }
}

struct PTPResponsePacket {
    let rawCode: UInt16
    let code: SonyPTPResponseCode
    let parameters: [UInt32]

    var isOK: Bool { rawCode == SonyPTPResponseCode.ok.rawValue }

    init(data: Data) {
        guard data.count >= 2 else {
            self.rawCode = 0
            self.code = .unknown
            self.parameters = []
            return
        }
        let codeVal = data.withUnsafeBytes { ptr -> UInt16 in
            let b0 = UInt16(ptr[0])
            let b1 = UInt16(ptr[1])
            return b0 | (b1 << 8)
        }
        self.rawCode = codeVal
        self.code = SonyPTPResponseCode(raw: codeVal)

        var parsedParams: [UInt32] = []
        var offset = 2
        while offset + 4 <= data.count {
            let value = data.withUnsafeBytes { ptr -> UInt32 in
                let b0 = UInt32(ptr[offset])
                let b1 = UInt32(ptr[offset + 1])
                let b2 = UInt32(ptr[offset + 2])
                let b3 = UInt32(ptr[offset + 3])
                return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
            }
            parsedParams.append(value)
            offset += 4
        }
        self.parameters = parsedParams
    }

    var hexSummary: String {
        String(format: "Resp=0x%04X", rawCode)
    }
}

// MARK: - Sony Live View Payload Extractor

enum SonyLiveViewParser {
    /// Extracts a valid JPEG frame from a Sony PTP `GetObject(0xFFFFC002)` payload.
    ///
    /// Sony Alpha bodies wrap Live View frames with an 8-byte header (`[jpegOffset: UInt32 LE][jpegSize: UInt32 LE]`)
    /// followed by optional AF/metadata blocks before the JPEG stream (`0xFF 0xD8` ... `0xFF 0xD9`).
    /// This parser validates the 8-byte header first for O(1) slicing, and safely falls back to scanning
    /// for SOI (`0xFF 0xD8`) and EOI (`0xFF 0xD9`) markers across firmware variants.
    static func extractJPEG(from payload: Data) -> Data? {
        let count = payload.count
        guard count >= 16 else { return nil }

        // Fast path: Check standard Sony 8-byte header [offset: UInt32 LE, length: UInt32 LE]
        let headerOffset = Int(readUInt32LE(payload, at: 0))
        let headerLength = Int(readUInt32LE(payload, at: 4))
        if headerOffset >= 8,
           headerLength > 128,
           headerOffset + headerLength <= count,
           payload[headerOffset] == 0xFF,
           payload[headerOffset + 1] == 0xD8 {
            return payload.subdata(in: headerOffset..<(headerOffset + headerLength))
        }

        // Fallback path: Scan dynamically for SOI (0xFF 0xD8) and final EOI (0xFF 0xD9)
        var startIndex: Int?
        var endIndex: Int?

        payload.withUnsafeBytes { rawBuffer in
            guard let bytes = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }

            // Find first SOI marker (0xFF 0xD8 0xFF)
            let maxStart = min(count - 3, 2048)
            if maxStart > 0 {
                for i in 0..<maxStart {
                    if bytes[i] == 0xFF && bytes[i + 1] == 0xD8 && bytes[i + 2] == 0xFF {
                        startIndex = i
                        break
                    }
                }
            }

            guard let soi = startIndex else { return }

            // Find last EOI marker (0xFF 0xD9) scanning backwards from the end
            var j = count - 2
            while j > soi + 2 {
                if bytes[j] == 0xFF && bytes[j + 1] == 0xD9 {
                    endIndex = j + 2
                    break
                }
                j -= 1
            }
        }

        guard let soi = startIndex, let eoi = endIndex, eoi > soi + 128 else {
            return nil
        }
        return payload.subdata(in: soi..<eoi)
    }

    /// Scans `SDIOGetAllExtDevicePropInfo` (`0x9209`) binary payload for property `0xD221` (Live View Ready).
    /// Returns `true` if property `0xD221` is found with a non-zero current value, or `nil` if not located.
    static func parseLiveViewReadyHint(from propData: Data) -> Bool? {
        guard propData.count >= 16 else { return nil }
        // In Sony's extended device prop list, each property begins with:
        // [propCode: UInt16 LE][dataType: UInt16 LE][getSet: UInt8][flag: UInt8][defaultVal][currentVal]
        // For 0xD221 (LiveViewStatus), dataType is 0x0002 (UInt8), so layout is:
        // 21 D2 02 00 <getSet> <flag> <defaultByte> <currentByte>
        let pattern: [UInt8] = [0x21, 0xD2, 0x02, 0x00]
        let bytes = [UInt8](propData)
        guard bytes.count >= 10 else { return nil }
        for i in 0..<(bytes.count - 8) {
            if bytes[i] == pattern[0] &&
               bytes[i + 1] == pattern[1] &&
               bytes[i + 2] == pattern[2] &&
               bytes[i + 3] == pattern[3] {
                let currentValue = bytes[i + 7]
                return currentValue != 0
            }
        }
        return nil
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        data.withUnsafeBytes { ptr in
            let b0 = UInt32(ptr[offset])
            let b1 = UInt32(ptr[offset + 1])
            let b2 = UInt32(ptr[offset + 2])
            let b3 = UInt32(ptr[offset + 3])
            return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
        }
    }

    /// Encodes a 2-byte little-endian `UInt16` payload used for `SDIOControlDevice` (`0x9207`).
    static func controlPayload(state: SonyButtonState) -> Data {
        var val = state.rawValue.littleEndian
        return Data(bytes: &val, count: MemoryLayout<UInt16>.size)
    }
}
