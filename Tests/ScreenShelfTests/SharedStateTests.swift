import Testing

/// Tests that change the history in AppState.shared. They run one at a time, so they don't get in each other's way.
@Suite(.serialized) enum SharedStateTests {}
