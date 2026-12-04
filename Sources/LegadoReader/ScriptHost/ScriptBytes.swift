import Foundation
import CoreFoundation

enum ScriptBytes {
    static func values(_ object: Any) throws -> [Int] {
        guard let array = object as? [NSNumber], array.count <= 1024 * 1024,
              array.allSatisfy({ CFGetTypeID($0) != CFBooleanGetTypeID() && $0.doubleValue.isFinite &&
                  $0.doubleValue.rounded() == $0.doubleValue && (-128...255).contains($0.doubleValue) }) else {
            throw ReaderError.unsupported("字节数组需要范围内的整数，不接受 Boolean 或小数")
        }
        return array.map(\.intValue)
    }
}
