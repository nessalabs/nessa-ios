extension WorkContext {
  /// What the person calls the computer this place belongs to.
  var computerName: String? { computers().first { $0.gatewayID == gateway }?.label }
}
