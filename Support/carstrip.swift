// actool always embeds flattened bitmap fallbacks (~1.9 MB) for an Icon Composer icon and has no flag to
// skip them. macOS 26 renders the icon from its vector layer stack, so this drops the bitmaps through
// CoreUI's private mutable CAR storage.
import Foundation

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("usage: carstrip Assets.car\n".data(using: .utf8)!)
    exit(2)
}
guard dlopen("/System/Library/PrivateFrameworks/CoreUI.framework/CoreUI", RTLD_NOW) != nil,
      let storageClass = NSClassFromString("CUIMutableCommonAssetStorage") as? NSObject.Type,
      let msgSend = dlsym(dlopen(nil, RTLD_NOW), "objc_msgSend")
else {
    FileHandle.standardError.write("carstrip: CoreUI unavailable\n".data(using: .utf8)!)
    exit(1)
}

typealias OpenFn = @convention(c) (AnyObject, Selector, NSString, Bool) -> AnyObject?
typealias PointerFn = @convention(c) (AnyObject, Selector) -> UnsafeRawPointer
typealias KeyFn = @convention(c) (AnyObject, Selector, UnsafeRawPointer, UInt) -> Bool
typealias RemoveFn = @convention(c) (AnyObject, Selector, UnsafeRawPointer, UInt) -> Void
typealias WriteFn = @convention(c) (AnyObject, Selector, Bool) -> Bool
typealias VisitBlock = @convention(block) (UnsafeRawPointer?, AnyObject?) -> Void

let storage = unsafeBitCast(msgSend, to: OpenFn.self)(
    storageClass.perform(NSSelectorFromString("alloc")).takeUnretainedValue(),
    NSSelectorFromString("initWithPath:forWriting:"), CommandLine.arguments[1] as NSString, true
) as! NSObject

let format = unsafeBitCast(msgSend, to: PointerFn.self)(storage, NSSelectorFromString("keyFormat"))
let attributes = (0..<Int(format.load(fromByteOffset: 8, as: UInt32.self))).map {
    UInt16(format.load(fromByteOffset: 12 + 4 * $0, as: UInt32.self))
}

let argbFormat: UInt32 = 0x4152_4742
let bitmapLayouts: Set<UInt16> = [12, 1003, 1004]
var doomed: [[UInt16]] = []

let visit: VisitBlock = { tokens, value in
    guard let tokens, let csi = value as? Data, csi.count > 38 else { return }
    let pixelFormat = csi.subdata(in: 24..<28).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
    let layout = csi.subdata(in: 36..<38).withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) }
    guard pixelFormat == argbFormat, bitmapLayouts.contains(layout) else { return }
    var values: [UInt16: UInt16] = [:]
    var offset = 0
    while case let attribute = tokens.load(fromByteOffset: offset, as: UInt16.self), attribute != 0 {
        values[attribute] = tokens.load(fromByteOffset: offset + 2, as: UInt16.self)
        offset += 4
    }
    doomed.append(attributes.map { values[$0] ?? 0 })
}
_ = storage.perform(NSSelectorFromString("enumerateKeysAndObjectsUsingBlock:"), with: visit)

for key in doomed {
    key.withUnsafeBytes { bytes in
        let length = UInt(bytes.count)
        guard unsafeBitCast(msgSend, to: KeyFn.self)(
            storage, NSSelectorFromString("assetExistsForKeyData:length:"), bytes.baseAddress!, length
        ) else { return }
        unsafeBitCast(msgSend, to: RemoveFn.self)(
            storage, NSSelectorFromString("removeAssetForKey:withLength:"), bytes.baseAddress!, length
        )
    }
}

guard unsafeBitCast(msgSend, to: WriteFn.self)(storage, NSSelectorFromString("writeToDiskAndCompact:"), true) else {
    FileHandle.standardError.write("carstrip: write failed\n".data(using: .utf8)!)
    exit(1)
}
print("carstrip: removed \(doomed.count) bitmap renditions")
