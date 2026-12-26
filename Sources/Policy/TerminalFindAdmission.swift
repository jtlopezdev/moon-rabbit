/// Search can finish after intake has changed the source. Only the observation
/// that justified a result may be scrolled or presented. Retry at most once.
enum TerminalFindAdmission {
    case apply, retry, busy

    static func decide(sampled: UInt64, live: UInt64, retrying: Bool) -> Self {
        if sampled == live { return .apply }
        return retrying ? .busy : .retry
    }
}
