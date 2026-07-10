// Outcome test: seed the demo, estimate every appointment, and assert the dashboard
// summary matches the hand-computed expected split across the four coverage situations.
// Runs credential-free against the shipped seed data (self-contained core).
workflow_test "estimates_end_to_end" {
  tags = ["engine", "e2e", "critical"]
  stack {
    api.call "seed" verb=POST {
      api_group = "PatientCostEstimator"
    } as $seed
    expect.to_equal ($seed.patients) { value = 4 }
    expect.to_equal ($seed.appointments) { value = 5 }

    api.call "estimate/all" verb=POST {
      api_group = "PatientCostEstimator"
    } as $run
    expect.to_equal ($run.estimated) { value = 5 }

    api.call "summary" verb=GET {
      api_group = "PatientCostEstimator"
    } as $sum
    expect.to_equal ($sum.appointments) { value = 5 }
    expect.to_equal ($sum.cleared) { value = 3 }
    expect.to_equal ($sum.high_cost) { value = 1 }
    expect.to_equal ($sum.needs_action) { value = 1 }
    expect.to_equal ($sum.total_patient_responsibility) { value = 1875 }
  }
  guid = "PwlYWGvWf78Z70oaSTwpMc_YVqw"
}
