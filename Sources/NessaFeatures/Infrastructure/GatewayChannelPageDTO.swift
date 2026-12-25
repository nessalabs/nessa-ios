import Foundation

/// One page of `projects.list`, checked against the gateway's ProjectsListResult before it
/// becomes an application value.
struct GatewayChannelPageDTO: Decodable {
  let page: NessaChannelPage
  init(from decoder: Decoder) throws {
    try validateGatewayWire(decoder, named: "ProjectsListResult")
    page = try NessaChannelPage(from: decoder)
  }
}
