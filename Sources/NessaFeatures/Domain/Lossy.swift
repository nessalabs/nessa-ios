/// One element of a list, left out rather than failing the list when it does not decode.
struct Lossy<Value: Decodable>: Decodable {
  let value: Value?
  init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}
extension Lossy: Sendable where Value: Sendable {}
