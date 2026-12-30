# frozen_string_literal: true

require Rails.root.join("lib/request_wait_diagnostics")
Rails.application.config.middleware.insert_before(0, RequestWaitDiagnostics)
