import Foundation
import Testing

@testable import NessaFeatures

@Test func aChannelOpensAtTheCoordinatorTheGatewayNames() throws {
  let json = Data(
    #"{"channelId":"ch_aaaaaaaaaa","name":"Conversations","folder":"/f","agent":"claude","coordinatorConversationId":"0c2f8b7e-1a2b-4c3d-8e9f-0a1b2c3d4e5f","coordinatorOn":true}"#
      .utf8)
  let channel = try JSONDecoder().decode(NessaChannel.self, from: json)
  #expect(channel.agent == "claude")
  #expect(channel.coordinator == "0c2f8b7e-1a2b-4c3d-8e9f-0a1b2c3d4e5f")
}

@Test func aChannelWithItsCoordinatorOffOpensAtNone() throws {
  let json = Data(
    #"{"channelId":"ch_aaaaaaaaaa","name":"x","folder":"/f","agent":null,"coordinatorConversationId":"0c2f8b7e-1a2b-4c3d-8e9f-0a1b2c3d4e5f","coordinatorOn":false}"#
      .utf8)
  let channel = try JSONDecoder().decode(NessaChannel.self, from: json)
  #expect(channel.coordinator == nil && channel.agent == nil)
}

@Test func anOlderChannelWithoutCoordinatorFieldsStillReads() throws {
  let json = Data(#"{"channelId":"default","name":"Default","folder":"/f"}"#.utf8)
  let channel = try JSONDecoder().decode(NessaChannel.self, from: json)
  #expect(channel.coordinator == nil && channel.isDefault)
}
