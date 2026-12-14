import Foundation

extension NSNumber {
    /// Verdadeiro para `true` e `false` lidos por `JSONSerialization`, que também os entrega como `NSNumber`.
    var isJSONBoolean: Bool {
        #if canImport(Darwin)
        return CFGetTypeID(self) == CFBooleanGetTypeID()
        #else
        // Fora do macOS não há `CFBoolean` público; o JSON só produz inteiros de 64 bits, `Double` e booleanos.
        return ["c", "B"].contains(String(cString: objCType))
        #endif
    }
}
