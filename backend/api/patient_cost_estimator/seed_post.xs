// POST /seed - Load the demo plans, patients, fee schedule, and appointments.
// Idempotent one-call loader that gives a forker a working demo out of the box.
query "seed" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Load demo reference + patient data so the app runs against seed data. Safe to call repeatedly."
  input {
  }
  stack {
    function.run "engine/seed_demo" {
      input = {}
    } as $result
  }
  response = $result
  guid = "6tLRcLNyetynwZmsIoxNB59dWyI"
}
